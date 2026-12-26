// `make fuzz` against stand-in fuzz tests (no Dart, no real fuzzing): discovery by tag, the budget and seeds
// handed to each test, the PASS/FAIL line of each, every way a test can fail, and that a hung test is killed
// with what it started.
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { findFuzzTests } from '../run.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const runner = join(here, '../run.mjs');
const standin = join(here, 'standin.mjs');
const scratch = mkdtempSync(join(tmpdir(), 'golpo-fuzz-test-'));
after(() => rmSync(scratch, { recursive: true, force: true }));

let counter = 0;
/** A tree with a package holding the named stand-in tests (`mode` -> `<mode>_fuzz_test.dart`). */
function tree(modes, extra = {}) {
  const root = join(scratch, `tree-${++counter}`);
  const pkg = join(root, 'packages/demo');
  mkdirSync(join(pkg, 'test/fuzz'), { recursive: true });
  writeFileSync(join(pkg, 'pubspec.yaml'), 'name: demo\n');
  for (const mode of modes) writeFileSync(join(pkg, `test/fuzz/${mode}_fuzz_test.dart`), `@Tags(['fuzz'])\nlibrary;\nvoid main() {}\n`);
  for (const [path, text] of Object.entries(extra)) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), text);
  }
  return root;
}

function make(root, { minutes = '0.05', env = {} } = {}) {
  const r = spawnSync('node', [runner], {
    encoding: 'utf8',
    env: {
      ...process.env,
      FUZZ_MINUTES: minutes,
      FUZZ_SEED_BASE: '',
      GOLPO_FUZZ_ROOT: root,
      GOLPO_FUZZ_COMMAND: `node ${standin}`,
      GOLPO_FUZZ_GRACE_SECONDS: '1',
      ...env,
    },
  });
  return { status: r.status, out: r.stdout + r.stderr };
}

const summary = (out) => out.slice(out.indexOf('make fuzz summary'));

test('finds a test by its tag, in any package, and nothing else', () => {
  const root = tree(['pass'], {
    'app/test/other_test.dart': `@Tags(["a", "fuzz"])\nlibrary;\n`,
    'app/test/untagged_test.dart': `@Tags(['plugin-package'])\nlibrary;\n// mentions fuzz in a comment\n`,
    'app/test/plain_test.dart': `void main() {}\n`,
    'packages/demo/node_modules/x/skipped_test.dart': `@Tags(['fuzz'])\nlibrary;\n`,
    'packages/demo/build/skipped_test.dart': `@Tags(['fuzz'])\nlibrary;\n`,
    'packages/demo/test/fuzz/helper.dart': `@Tags(['fuzz'])\nlibrary;\n`,
  });
  const found = findFuzzTests(root).map((f) => f.slice(root.length + 1));
  assert.deepEqual(found.sort(), ['app/test/other_test.dart', 'packages/demo/test/fuzz/pass_fuzz_test.dart']);
});

test('finds the real fuzz tests of this repository', () => {
  const found = findFuzzTests();
  assert.ok(found.some((f) => f.endsWith('packages/golpo_plugin_host/test/fuzz/package_fuzz_test.dart')), found.join('\n'));
});

test('a passing test: PASS line with cases, seed range and duration; exit 0; the budget and a seed reach the test', () => {
  const { status, out } = make(tree(['pass']), { minutes: '0.5' });
  assert.equal(status, 0, out);
  assert.match(out, /STANDIN pass budget=30 seed=\d+ replaySeed=""/);
  const seed = Number(/seed=(\d+)/.exec(out)[1]);
  assert.match(summary(out), new RegExp(`PASS packages/demo/test/fuzz/pass_fuzz_test.dart: cases=123 seeds=${seed}..${seed + 122} duration=1.5s`));
  assert.match(out, /PASS make fuzz \(1 test\(s\)\)/);
});

test('the test runs inside its own package directory', () => {
  const root = tree(['pass']);
  const { out } = make(root);
  assert.ok(out.includes(`cwd=${join(root, 'packages/demo')}`) || out.includes('cwd=') && out.includes('packages/demo'), out);
});

test('the default budget is 15 minutes', () => {
  const { out } = make(tree(['pass']), { minutes: '', env: { FUZZ_MINUTES: '' } });
  assert.match(out, /budget=900 /);
  assert.match(out, /15 minute\(s\) each/);
});

test('each test gets its own fresh seed; FUZZ_SEED_BASE fixes it; a stray FUZZ_SEED does not turn a run into a replay', () => {
  const a = make(tree(['pass', 'second']), { env: { FUZZ_SEED: '99' } });
  const seeds = [...a.out.matchAll(/STANDIN \w+ budget=\d+ seed=(\d+) replaySeed=""/g)].map((m) => m[1]);
  assert.equal(seeds.length, 2, a.out);
  assert.notEqual(seeds[0], seeds[1]);
  const b = make(tree(['pass']), { env: { FUZZ_SEED_BASE: '4242' } });
  assert.match(b.out, /seed=4242 /);
  assert.match(b.out, /seeds=4242\.\.4364/);
});

test('a failing test: FAIL with its seed and the replay command; exit 1; the other tests still run', () => {
  const { status, out } = make(tree(['fail', 'pass']), { env: { FUZZ_SEED_BASE: '1000' } });
  assert.equal(status, 1, out);
  const s = summary(out);
  assert.match(s, /FAIL packages\/demo\/test\/fuzz\/fail_fuzz_test.dart: 1 failing case\(s\)/);
  assert.match(s, /FUZZ-FAILURE name=fail seed=1004 \(replay: FUZZ_SEED=1004\)/);
  assert.match(s, /replay one case: .*FUZZ_SEED=<seed>/);
  assert.match(s, /PASS packages\/demo\/test\/fuzz\/pass_fuzz_test.dart/);
  assert.match(s, /FAIL make fuzz \(1 of 2 failed\)/);
});

test('a test that prints no result line is a failure, with the end of its output', () => {
  for (const mode of ['silent', 'crash']) {
    const { status, out } = make(tree([mode]));
    assert.equal(status, 1, out);
    assert.match(summary(out), /FAIL .*: exit \d+ and no FUZZ-RESULT line/);
  }
  assert.match(make(tree(['crash'])).out, /Unhandled exception: boom/);
});

test('a test that dies mid-case (a native crash) is reported with the seed it was running and its input', () => {
  const { status, out } = make(tree(['died']), { env: { FUZZ_SEED_BASE: '1000' } });
  assert.equal(status, 1, out);
  assert.match(summary(out), /FAIL .*: exit null and no FUZZ-RESULT line/); // killed by SIGABRT: no exit code
  assert.match(summary(out), /the process died while running seed 1041 of died \(replay: FUZZ_SEED=1041\)/);
  assert.match(summary(out), /case file: .*died-current-input\.js/);
});

test('a PASS line with a non-zero exit, and a run of zero cases, are failures', () => {
  assert.match(summary(make(tree(['passbutexit'])).out), /FAIL .*: exit 3/);
  assert.match(summary(make(tree(['nocases'])).out), /FAIL .*: ran no case/);
});

test('a test that outlives its budget is killed together with what it started', () => {
  const pidfile = join(scratch, 'hang.pid');
  const started = Date.now();
  const { status, out } = make(tree(['hang']), { minutes: '0.02', env: { STANDIN_PIDFILE: pidfile } });
  assert.equal(status, 1, out);
  assert.match(summary(out), /FAIL .*: did not stop within its budget of 1 s plus 1 s grace; killed/);
  assert.ok(Date.now() - started < 20_000, 'the runner waited far too long');
  const pid = Number(readFileSync(pidfile, 'utf8'));
  assert.throws(() => process.kill(pid, 0), /ESRCH/, `process ${pid} is still alive`);
});

test('Ctrl-C ends the running test and what it started; exit 130', async () => {
  const pidfile = join(scratch, 'interrupted.pid');
  const child = spawn('node', [runner], {
    stdio: 'ignore',
    env: { ...process.env, FUZZ_MINUTES: '5', FUZZ_SEED_BASE: '', GOLPO_FUZZ_ROOT: tree(['hang']), GOLPO_FUZZ_COMMAND: `node ${standin}`, STANDIN_PIDFILE: pidfile },
  });
  const closed = new Promise((done) => child.on('close', done));
  const written = () => existsSync(pidfile) && readFileSync(pidfile, 'utf8') !== '';
  for (let i = 0; i < 200 && !written(); i++) await new Promise((r) => setTimeout(r, 50));
  const pid = Number(readFileSync(pidfile, 'utf8'));
  child.kill('SIGINT');
  assert.equal(await closed, 130);
  await new Promise((r) => setTimeout(r, 300));
  try {
    assert.throws(() => process.kill(pid, 0), /ESRCH/, `process ${pid} is still alive`);
  } finally {
    try {
      process.kill(pid, 'SIGKILL'); // only the stand-in's own `sleep`, when the assertion failed
    } catch {
      /* already gone */
    }
  }
});

test('no fuzz test at all is a failure, not a silent pass', () => {
  const { status, out } = make(tree([]));
  assert.equal(status, 1);
  assert.match(out, /FAIL: no fuzz test found/);
});

test('a bad FUZZ_MINUTES is refused with status 2 and runs nothing', () => {
  for (const bad of ['abc', '0', '-3', '9999']) {
    const { status, out } = make(tree(['pass']), { minutes: bad });
    assert.equal(status, 2, `${bad}: ${out}`);
    assert.match(out, /refused: FUZZ_MINUTES/);
    assert.doesNotMatch(out, /STANDIN/);
  }
});

test('--minutes is the same as FUZZ_MINUTES', () => {
  const root = tree(['pass']);
  const r = spawnSync('node', [runner, '--minutes', '2'], {
    encoding: 'utf8',
    env: { ...process.env, FUZZ_MINUTES: '', GOLPO_FUZZ_ROOT: root, GOLPO_FUZZ_COMMAND: `node ${standin}`, FUZZ_SEED_BASE: '' },
  });
  assert.match(r.stdout, /budget=120 /);
});

test('the Makefile target passes FUZZ_MINUTES on and defaults it to 15', () => {
  const makefile = readFileSync(join(here, '../../../Makefile'), 'utf8');
  assert.match(makefile, /^FUZZ_MINUTES \?= 15$/m);
  assert.match(makefile, /^fuzz:.*\n\t@?FUZZ_MINUTES="\$\(FUZZ_MINUTES\)" node tools\/fuzz\/run\.mjs/m);
  assert.ok(existsSync(runner));
});
