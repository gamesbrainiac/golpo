// The script of the CI job `prerelease` (bootstrap-foundation 7.32), taken out of ci.yml and run as GitHub runs it, against a fake
// `gh` (fake-gh-releases.mjs). Nothing here reaches GitHub. That the guard allows only this text is in no-torrent-tests.test.mjs.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { parseYaml } from '../no-torrent-tests.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const job = parseYaml(readFileSync(join(here, '../../../.github/workflows/ci.yml'), 'utf8')).jobs.prerelease;
const base = mkdtempSync(join(tmpdir(), 'golpo-prerelease-'));
after(() => rmSync(base, { recursive: true, force: true }));

const COMMIT = '71bc829d430522036e793c36ca46df350f7bcb39';
const TAG = 'test-71bc829d';
const APK = 'Golpo-Open-test-71bc829d.apk';
const sha = (bytes) => createHash('sha256').update(bytes).digest('hex');
const SUM = sha('the apk');
const LIVE = { tag_name: TAG, draft: false, prerelease: true, assets: [{ name: APK, digest: `sha256:${'a'.repeat(64)}` }] };
const REF = { ref: `refs/tags/${TAG}`, object: { sha: COMMIT } };
const OTHERS = [{ tag_name: 'v1.0.0', draft: false, prerelease: false, assets: [] }, { ...LIVE, tag_name: 'test-00000000' }];

let count = 0;
/** A "repository" and one run of the job in it; `run` can be called again for a second run. */
function world({ files = { 'golpo-open-test-71bc829d4305.apk': 'the apk' }, artifact = {}, ...more } = {}) {
  const dir = join(base, `w${count++}`);
  mkdirSync(join(dir, 'bin'), { recursive: true });
  mkdirSync(join(dir, 'zip'));
  symlinkSync(join(here, 'fake-gh-releases.mjs'), join(dir, 'bin/gh'));
  for (const [name, text] of Object.entries(files)) writeFileSync(join(dir, 'zip', name), text);
  assert.equal(spawnSync('zip', ['-q', '../artifact.zip', ...Object.keys(files)], { cwd: join(dir, 'zip') }).status, 0);
  const at = join(dir, 'state.json');
  const w = {
    dir,
    read: () => JSON.parse(readFileSync(at, 'utf8')),
    set: (change) => writeFileSync(at, JSON.stringify({ ...w.read(), ...change })),
    run(env = {}) {
      const temp = mkdtempSync(join(dir, 'temp-'));
      writeFileSync(join(temp, 'step.sh'), job.steps[0].run);
      const summary = join(temp, 'summary.md');
      writeFileSync(summary, '');
      const r = spawnSync('bash', ['--noprofile', '--norc', '-eo', 'pipefail', join(temp, 'step.sh')], {
        encoding: 'utf8',
        cwd: temp,
        env: {
          PATH: `${join(dir, 'bin')}:${dirname(process.execPath)}:${process.env.PATH}`, HOME: dir, FAKE_STATE: at, RUNNER_TEMP: temp, GITHUB_STEP_SUMMARY: summary,
          GITHUB_SHA: COMMIT, GITHUB_REPOSITORY: 'gamesbrainiac/golpo', GITHUB_RUN_ID: '42', GH_TOKEN: 'the-run', APK_SHA256: SUM, ARTIFACT_ID: '7', WHATS_NEW: '- You can group books.', ...env,
        },
      });
      return { code: r.status, out: r.stdout + r.stderr, summary: readFileSync(summary, 'utf8') };
    },
  };
  writeFileSync(at, JSON.stringify({ releases: OTHERS, refs: [], artifact: { id: 7, run: 42, name: `golpo-open-test-${COMMIT}`, zip: join(dir, 'artifact.zip'), ...artifact }, calls: [], ...more }));
  return w;
}
const creates = (w) => w.read().calls.filter((c) => c[0] !== 'api');

/** The job stops, says why, and the releases and tags are as before. */
function stops(w, why, env) {
  const { releases, refs } = w.read();
  const r = w.run(env);
  assert.notEqual(r.code, 0, r.out);
  assert.match(r.out, why);
  assert.deepEqual(w.read().releases, releases);
  assert.deepEqual(w.read().refs, refs);
  return r;
}

const hasJq = spawnSync('jq', ['--version']).status === 0;
describe('the job prerelease', { skip: hasJq ? false : 'needs jq, which stands in for the filter inside gh' }, () => {
  it('adds one pre-release for the commit, never the latest, with the APK and what to know about it', () => {
    const w = world();
    const r = w.run();
    assert.equal(r.code, 0, r.out);
    const { releases, refs } = w.read();
    const [made, ...rest] = releases;
    assert.deepEqual(rest, OTHERS);
    assert.deepEqual({ ...made, body: '' }, { tag_name: TAG, draft: false, prerelease: true, latest: false, name: 'Golpo Open test build 71bc829d', target: COMMIT, body: '', assets: [{ name: APK, digest: `sha256:${SUM}` }] });
    assert.deepEqual(refs, [REF]);
    for (const p of [/^\*\*What's new\*\*\n\n- You can group books\.\n\nThis is a \*\*test build\*\*/, /not a finished release/, /its own temporary key/, /cannot update another Golpo Open, and later builds cannot update it/, /Make a backup/, /Nobody has started this exact file/, new RegExp(`commit \`${COMMIT}\``), new RegExp(`\`${SUM}\`\n$`)]) assert.match(made.body, p);
    assert.doesNotMatch(made.body, /tablet|full test run|^ /m);
    assert.match(r.summary, /releases\/tag\/test-71bc829d/);
  });

  it('the text of what is new is written as it is, and nothing in it is run', () => {
    const text = '- 100% %s %n \\n `touch injected` $(touch injected) ${HOME} \'"; touch injected; "\'\nTEXT\n- $GH_TOKEN ::set-output name=x::y';
    const w = world();
    const r = w.run({ WHATS_NEW: text });
    assert.equal(r.code, 0, r.out);
    assert.ok(w.read().releases[0].body.startsWith(`**What's new**\n\n${text}\n\nThis is a **test build**`), w.read().releases[0].body);
    assert.equal(spawnSync('find', [w.dir, '-name', 'injected*'], { encoding: 'utf8' }).stdout, '');
  });

  it('without a usable text there is no release', () => {
    for (const WHATS_NEW of ['', 'x'.repeat(8001), 'ask @somebody', '<img src=x>']) stops(world(), /no usable text/, { WHATS_NEW });
  });

  it('refuses a picture and a link to another place even when the job apk let it through', () => {
    for (const WHATS_NEW of ['![x](https://nafiulis.me/golpo/x.png)', 'https://example.org', 'HTTP://example.org', 'www.example.org', '[x](//example.org)', '[x](../../../evil)', '[x][y]', '[x]: //example.org', 'https://github.com/gamesbrainiac/golpo-other', 'https://github.com/gamesbrainiac/golpo/../../evil', 'https://github.com/gamesbrainiac/golpo/%2e%2e/x', 'https://nafiulis.me/golpo.example.org', 'https://nafiulis.me/golpo https://example.org', '- fine\n- [x](https://example.org)', 'x &#64;name', 'a ##[error]b']) {
      const w = world();
      stops(w, /a picture or a link that is not allowed/, { WHATS_NEW });
      assert.equal(creates(w).length, 0);
    }
    for (const WHATS_NEW of ['See https://nafiulis.me/golpo.', '- [Guide](https://nafiulis.me/golpo/guide/#start), [code](https://github.com/gamesbrainiac/golpo/releases)\n- **New:** 100% yours & more!', 'আপনার বই']) {
      const r = world().run({ WHATS_NEW });
      assert.equal(r.code, 0, r.out);
    }
  });

  it('a second run changes nothing and passes, also when it built another file', () => {
    const w = world();
    assert.equal(w.run().code, 0);
    const { releases, refs } = w.read();
    const again = w.run({ APK_SHA256: 'b'.repeat(64) });
    assert.equal(again.code, 0, again.out);
    assert.match(again.summary, /already on the .*Nothing was changed/);
    assert.deepEqual([w.read().releases, w.read().refs], [releases, refs]);
    assert.equal(creates(w).length, 1);
  });

  it('a run that was cut off in the upload leaves only a draft; the next one leaves that alone and publishes its own', () => {
    const w = world({ fault: 'killed' });
    assert.notEqual(w.run().code, 0);
    assert.deepEqual(w.read().releases.map((x) => x.draft), [true, false, false], 'nobody but the owner sees it');
    w.set({ fault: '' });
    const r = w.run();
    assert.equal(r.code, 0, r.out);
    const mine = w.read().releases.filter((x) => x.tag_name === TAG);
    assert.deepEqual(mine.map((x) => [x.draft, x.assets.length]), [[false, 1], [true, 0]]);
  });

  it('a failed upload publishes nothing and the job is red', () => {
    stops(world({ fault: 'upload' }), /the upload failed/);
  });

  it('a tag that is already on this commit is used, one on another commit stops the job', () => {
    const w = world({ refs: [REF] });
    assert.equal(w.run().code, 0);
    assert.deepEqual(w.read().refs, [REF]);
    const other = world({ refs: [{ ...REF, object: { sha: 'c'.repeat(40) } }] });
    stops(other, /The tag test-71bc829d exists and is not this commit/);
    assert.equal(creates(other).length, 0);
    assert.equal(world({ refs: [{ ref: `refs/tags/${TAG}-x`, object: { sha: 'c'.repeat(40) } }] }).run().code, 0, 'a longer name is another tag');
  });

  it('an existing release that is not this pre-release stops the job and stays as it is', () => {
    for (const change of [{ prerelease: false }, { assets: [] }, { assets: [{ name: 'other.apk', digest: `sha256:${SUM}` }] }]) {
      const w = world({ releases: [{ ...LIVE, ...change }], refs: [REF] });
      stops(w, /exists and is not the pre-release/);
      assert.equal(creates(w).length, 0);
    }
  });

  it('takes only the file of this run that the job apk measured', () => {
    for (const [w, why, env] of [
      [world(), /not the file that the job apk checked/, { APK_SHA256: 'b'.repeat(64) }],
      [world({ files: { 'a.apk': 'the apk', 'b.apk': 'more' } }), /not the file that the job apk checked/],
      [world({ artifact: { run: 41 } }), /not the test APK of this run/],
      [world({ artifact: { name: 'static' } }), /not the test APK of this run/],
      [world(), /HTTP 404/, { ARTIFACT_ID: '8' }],
    ]) {
      stops(w, why, env);
      assert.equal(creates(w).length, 0);
    }
  });

  it('starts nothing with a value that has not the shape of a commit, a hash or a number', () => {
    for (const env of [{ GITHUB_SHA: 'main' }, { APK_SHA256: '' }, { APK_SHA256: `${SUM}\nx` }, { ARTIFACT_ID: '' }, { ARTIFACT_ID: '7/../8' }]) {
      const w = world();
      stops(w, /cannot be read|did not say/, env);
      assert.deepEqual(w.read().calls, []);
    }
  });

  it('GitHub not answering is never taken for "there is no release"', () => {
    const w = world({ fault: 'offline', releases: [LIVE], refs: [REF] });
    stops(w, /error connecting/);
    assert.equal(w.read().calls.length, 1);
  });

  it('is red when the page shows another file than the one that was uploaded', () => {
    const r = world({ fault: 'damaged' }).run();
    assert.notEqual(r.code, 0);
    assert.match(r.out, /does not show the file that was uploaded/);
  });
});
