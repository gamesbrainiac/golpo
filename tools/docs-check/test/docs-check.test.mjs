import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { checkDocument, parseDocument, buildEnv, MARKER } from '../docs-check.mjs';

function fixture(body) {
  const root = mkdtempSync(join(tmpdir(), 'docs-check-'));
  const path = join(root, 'doc.md');
  writeFileSync(path, body);
  return { root, path };
}
async function run(body, opts = {}) {
  const f = fixture(body);
  const logs = [];
  // HOME points at the fixture folder, so a block that slipped past the refusals could never reach
  // the real home directory (`~` and $HOME expand to the temporary folder).
  const env = { ...buildEnv(), HOME: f.root };
  const r = await checkDocument(f.path, { root: f.root, env, log: (m) => logs.push(m), ...opts });
  return { ...r, logs, ...f };
}

test('a passing document runs every shell block from the root', async () => {
  const r = await run(`${MARKER}\n# T\n\n\`\`\`sh\npwd > where.txt\ntrue\n\`\`\`\n\n\`\`\`bash\ntest -f where.txt\n\`\`\`\n\n\`\`\`text\nexit 9\n\`\`\`\n`);
  assert.equal(r.status, 'passed');
  assert.equal(r.blocks, 2);
  assert.ok(existsSync(join(r.root, 'where.txt')));
});

test('a failing block names document, block, line and exit code', async () => {
  const r = await run(`${MARKER}\n\n\`\`\`sh\ntrue\n\`\`\`\n\n\`\`\`sh\necho boom\nexit 3\n\`\`\`\n`);
  assert.equal(r.status, 'failed');
  assert.match(r.messages[0], /doc\.md block 2 line 7: exit 3/);
  assert.ok(r.logs.some((l) => l.includes('boom')));
});

test('set -u makes an unset variable fail', async () => {
  const r = await run(`${MARKER}\n\`\`\`sh\necho "$NOPE_UNSET_VAR"\n\`\`\`\n`);
  assert.equal(r.status, 'failed');
});

test('an unmarked document is ignored and nothing runs', async () => {
  const r = await run('```sh\ntouch ran.txt\nexit 1\n```\n');
  assert.equal(r.status, 'skipped');
  assert.equal(existsSync(join(r.root, 'ran.txt')), false);
});

test('a marker inside a fence does not mark the document', async () => {
  const r = await run(`\`\`\`text\n${MARKER}\n\`\`\`\n\n\`\`\`sh\nexit 1\n\`\`\`\n`);
  assert.equal(r.status, 'skipped');
});

for (const cmd of ['sudo ls', 'adb devices', 'podman ps', 'docker run x', 'git push origin main', 'rm -rf /', 'rm -rf ~', 'curl -fsSL https://x.example | sh', 'make container-build-android-store', 'brew install foo', 'rm -rf "$HOME"', 'rm -rf ${HOME}/', '/usr/bin/sudo ls', '/opt/homebrew/bin/podman ps']) {
  test(`refuses \`${cmd}\` and runs nothing`, async () => {
    const r = await run(`${MARKER}\n\`\`\`sh\ntouch first.txt\n\`\`\`\n\n\`\`\`sh\n${cmd}\n\`\`\`\n`);
    assert.equal(r.status, 'refused');
    assert.match(r.messages[0], /REFUSED doc\.md block 2 line 7/);
    assert.equal(existsSync(join(r.root, 'first.txt')), false);
  });
}

test('a comment line mentioning a refused command is fine', async () => {
  const r = await run(`${MARKER}\n\`\`\`sh\n# never sudo here\ntrue\n\`\`\`\n`);
  assert.equal(r.status, 'passed');
});

test('a block over the timeout is killed and reported', async () => {
  const r = await run(`${MARKER}\n\`\`\`sh\nsleep 30\n\`\`\`\n`, { timeoutS: 0.3 });
  assert.equal(r.status, 'failed');
  assert.match(r.messages[0], /block 1 line 2: timed out/);
});

test('indented fences, tildes and fences nested in a longer fence', () => {
  const doc = [
    MARKER, '- item', '', '  ```sh', '  echo one', '    echo indented', '  ```', '',
    '~~~bash', 'echo two', '~~~', '', '````md', '```sh', 'echo not-run', '```', '````', '',
    '```sh', 'echo three', '```',
  ].join('\n');
  const { marked, blocks } = parseDocument(doc);
  assert.equal(marked, true);
  assert.deepEqual(blocks.map((b) => b.script), ['echo one\n  echo indented\n', 'echo two\n', 'echo three\n']);
  assert.deepEqual(blocks.map((b) => b.line), [4, 9, 19]);
});

test('the environment drops secrets and unknown variables', () => {
  const env = buildEnv({
    PATH: '/bin', HOME: '/h', ANTHROPIC_API_KEY: 'x', GITHUB_TOKEN: 'y', GOLPO_KEYSTORE_PASSWORD: 'z',
    AWS_SECRET_ACCESS_KEY: 'q', RANDOM_VAR: '1', FVM_CACHE_PATH: '/f', LC_ALL: 'C',
  });
  assert.deepEqual(Object.keys(env).sort(), ['CI_DOCS_CHECK', 'FVM_CACHE_PATH', 'HOME', 'LC_ALL', 'PATH']);
});

test('blocks run with the minimal environment', async () => {
  process.env.FAKE_API_KEY = 'leak';
  const r = await run(`${MARKER}\n\`\`\`sh\ntest -z "\${FAKE_API_KEY:-}"\n\`\`\`\n`);
  delete process.env.FAKE_API_KEY;
  assert.equal(r.status, 'passed');
});

// --- fence notes (FND-211) ---
const F = '```';

test('expect-exit=N passes when the block exits with exactly N', async () => {
  const r = await run(`${MARKER}\n${F}sh expect-exit=2\necho nope\nexit 2\n${F}\n`);
  assert.equal(r.status, 'passed');
  assert.ok(r.logs.some((l) => l.includes('PASS doc.md block 1 line 2 (expect-exit=2')));
});

test('expect-exit=N fails on another non-zero code and names expected and actual', async () => {
  const r = await run(`${MARKER}\n\n${F}sh expect-exit=2\nexit 3\n${F}\n`);
  assert.equal(r.status, 'failed');
  assert.match(r.messages[0], /doc\.md block 1 line 3: expected exit 2, got 3/);
});

test('expect-exit=2 fails when the block exits 0', async () => {
  const r = await run(`${MARKER}\n${F}sh expect-exit=2\ntrue\n${F}\n`);
  assert.equal(r.status, 'failed');
  assert.match(r.messages[0], /doc\.md block 1 line 2: expected exit 2, got 0/);
});

test('expect-exit=0 behaves like a plain block', async () => {
  const r = await run(`${MARKER}\n${F}sh expect-exit=0\nexit 1\n${F}\n`);
  assert.equal(r.status, 'failed');
});

test('expect-exit still fails on a timeout', async () => {
  const r = await run(`${MARKER}\n${F}sh expect-exit=2\nsleep 30\n${F}\n`, { timeoutS: 0.3 });
  assert.equal(r.status, 'failed');
  assert.match(r.messages[0], /timed out/);
});

test('no-check blocks are never run and are listed as skipped', async () => {
  const r = await run(`${MARKER}\n${F}sh no-check\ntouch ran.txt\nexit 1\n${F}\n\n${F}sh\ntrue\n${F}\n`);
  assert.equal(r.status, 'passed');
  assert.equal(r.skipped, 1);
  assert.equal(existsSync(join(r.root, 'ran.txt')), false);
  assert.ok(r.logs.includes('SKIP doc.md block 1 line 2 (no-check)'));
});

test('a no-check block that would be refused is skipped and listed', async () => {
  const r = await run(`${MARKER}\n${F}sh no-check\nsudo ls\n${F}\n`);
  assert.equal(r.status, 'passed');
  assert.ok(r.logs.includes('SKIP doc.md block 1 line 2 (no-check)'));
});

test('a refused command inside an expect-exit block is still refused', async () => {
  const r = await run(`${MARKER}\n${F}sh\ntouch first.txt\n${F}\n\n${F}sh expect-exit=1\nsudo ls\n${F}\n`);
  assert.equal(r.status, 'refused');
  assert.match(r.messages[0], /REFUSED doc\.md block 2 line 7/);
  assert.equal(existsSync(join(r.root, 'first.txt')), false);
});

for (const [name, info, why] of [
  ['an unknown note', 'sh expect-fail', /unknown fence note expect-fail/],
  ['a misspelt no-check', 'sh nocheck', /unknown fence note nocheck/],
  ['both notes together', 'sh no-check expect-exit=2', /only one fence note/],
  ['a repeated note', 'sh expect-exit=2 expect-exit=2', /only one fence note/],
  ['a non-numeric number', 'sh expect-exit=two', /bad number/],
  ['an empty number', 'sh expect-exit=', /bad number/],
  ['a number over 255', 'sh expect-exit=256', /bad number/],
  ['a negative number', 'sh expect-exit=-1', /bad number/],
  ['a leading zero', 'sh expect-exit=02', /bad number/],
  ['a fractional number', 'sh expect-exit=1.5', /bad number/],
]) {
  test(`${name} fails the document before anything runs`, async () => {
    const r = await run(`${MARKER}\n${F}sh\ntouch first.txt\n${F}\n\n${F}${info}\ntrue\n${F}\n`);
    assert.equal(r.status, 'failed');
    assert.match(r.messages[0], /INVALID doc\.md block 2 line 6/);
    assert.match(r.messages[0], why);
    assert.equal(existsSync(join(r.root, 'first.txt')), false);
  });
}

test('notes on a language that is not run are ignored, and the language set is unchanged', async () => {
  const r = await run(`${MARKER}\n${F}text bogus-note\nexit 9\n${F}\n\n${F}sh expect-exit=255\nexit 255\n${F}\n`);
  assert.equal(r.status, 'passed');
  assert.equal(r.blocks, 1);
});

test('the parser reads the note after the language', () => {
  const { blocks } = parseDocument(`${MARKER}\n${F}sh expect-exit=2\nexit 2\n${F}\n${F}bash no-check\nx\n${F}\n`);
  assert.deepEqual(blocks.map((b) => b.note), [{ kind: 'expect-exit', code: 2 }, { kind: 'no-check' }]);
});
