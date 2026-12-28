// release-prepare, step verify (task 4.5): every check on a fixture repository with stubs for the slow commands.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { STEPS, VERIFY_CHECKS, failureLine, main, runPrepare } from '../prepare.mjs';
import { appKeysText, testKeys } from '../first-party-packages.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { createPrepareRepo, startFakeApi } from './prepare-fixture.mjs';

const repos = [];
const apis = [];
after(async () => {
  for (const r of repos) r.cleanup();
  for (const a of apis) await a.close();
});
const repo = (opts) => { const r = createPrepareRepo(opts); repos.push(r); return r; };
const api = async (opts) => { const a = await startFakeApi(opts); apis.push(a); return a; };

async function prepare(r, { tag = 'v1.4.0', dryRun = false, fake, codeRepo = 'owner/code', steps = STEPS.filter((s) => s.id === 'verify') } = {}) {
  let text = '';
  const result = await runPrepare({ root: r.root, tag, dryRun, defaultBranch: 'main', codeRepo, api: fake?.url, io: { write: (t) => { text += t; } }, steps });
  return { ...result, text };
}

const ALL = ['check', 'flavour-parity', 'coverage', 'audit'];

describe('release-prepare verify', () => {
  it('passes on a clean tagged commit, runs the four slow steps in order and builds nothing', async () => {
    const r = repo();
    const result = await prepare(r, { fake: await api() });
    assert.equal(result.ok, true, result.text);
    assert.deepEqual(r.ran(), ALL);
    assert.ok(!r.ran().includes('build'));
  });

  it('stops at the failing scenario of make check, names it in one sentence and runs nothing after it', async () => {
    const r = repo({ failing: { check: 'Scenario: Resume after a call (features/playback/resume.feature:12) failed' } });
    const result = await prepare(r, { fake: await api() });
    assert.equal(result.ok, false);
    assert.equal(result.step, 'verify');
    assert.match(result.sentence, /`make check` failed with exit code 2/);
    assert.match(result.sentence, /Scenario: Resume after a call/);
    assert.deepEqual(r.ran(), ['check']);
    assert.match(result.text, /Nothing was built\./);
    assert.ok(!result.sentence.includes('\n'));
  });

  for (const target of ['flavour-parity', 'coverage', 'audit']) {
    it(`stops when make ${target} fails and runs nothing after it`, async () => {
      const r = repo({ failing: { [target]: `${target} broke` } });
      const result = await prepare(r, { fake: await api() });
      assert.equal(result.ok, false);
      assert.match(result.sentence, new RegExp(`\`make ${target}\` failed`));
      assert.deepEqual(r.ran(), ALL.slice(0, ALL.indexOf(target) + 1));
    });
  }

  it('refuses a malformed tag before anything else, also when it is an injection attempt', async () => {
    const r = repo();
    for (const tag of ['1.4.0', 'v1.4', 'v1.4.0; touch pwned', 'v01.4.0', 'v1.4.0-beta.1', '$(id)', 'v1.4.0\nx', '']) {
      const result = await prepare(r, { tag, fake: await api() });
      assert.equal(result.ok, false, tag);
      assert.match(result.sentence, /is not v<major>\.<minor>\.<patch>/);
    }
    assert.deepEqual(r.ran(), []);
    assert.ok(!existsSync(join(r.root, 'pwned')));
  });

  it('refuses a tag that does not exist, unless it is a dry run', async () => {
    const r = repo({ tagIt: false });
    const real = await prepare(r, { fake: await api() });
    assert.equal(real.ok, false);
    assert.match(real.sentence, /tag v1\.4\.0 does not exist/);
    assert.deepEqual(r.ran(), []);
    const dry = await prepare(r, { dryRun: true, fake: await api() });
    assert.equal(dry.ok, true, dry.text);
    assert.deepEqual(r.ran(), ALL);
  });

  it('refuses a tag that is not on the default branch, and a checkout that is not the tag', async () => {
    const r = repo();
    r.git('checkout', '-q', '-b', 'side');
    r.git('commit', '-q', '--allow-empty', '-m', 'feat: side');
    r.git('tag', 'v1.4.1');
    r.git('checkout', '-q', 'main');
    // the tag v1.4.1 is on `side` only; the checkout (main) is not the tagged commit
    const notChecked = await prepare(r, { tag: 'v1.4.1', fake: await api() });
    assert.match(notChecked.sentence, /not the one tag v1\.4\.1 points at/);
    r.git('checkout', '-q', 'side');
    const off = await prepare(r, { tag: 'v1.4.1', fake: await api() });
    assert.match(off.sentence, /tag v1\.4\.1 is not on the default branch main/);
    assert.deepEqual(r.ran(), []);
  });

  it('refuses a version that does not match pubspec.yaml or CHANGELOG.md', async () => {
    const r = repo();
    r.git('tag', 'v1.5.0');
    r.git('commit', '-q', '--allow-empty', '-m', 'x');
    const result = await prepare(r, { tag: 'v1.5.0', dryRun: true, fake: await api() });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /says 1\.5\.0 but pubspec\.yaml says 1\.4\.0/);
    assert.match(result.sentence, /no heading "## 1\.5\.0"/);
    assert.deepEqual(r.ran(), []);
  });

  it('fails on a deferred scenario of a released capability and names the scenario', async () => {
    const r = repo({ wipInReleased: true });
    const result = await prepare(r, { fake: await api() });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /scenario "Adding a book" of the released capability library is still deferred/);
    assert.deepEqual(r.ran(), []);
  });

  it('stops on an APK of a release of the code repository before any slow step', async () => {
    const r = repo();
    const fake = await api({ releases: [{ tag_name: 'v0.9.0', assets: [{ name: 'golpo-open-0.9.0-universal.apk' }] }] });
    const result = await prepare(r, { fake });
    assert.equal(result.ok, false);
    assert.match(result.sentence, /carries an APK \(v0\.9\.0: golpo-open-0\.9\.0-universal\.apk\)/);
    assert.deepEqual(r.ran(), []);
  });

  it('a real run without a network stops, a dry run says it could not check and goes on', async () => {
    const r = repo();
    const dead = { url: 'http://127.0.0.1:9' }; // nothing listens here
    const real = await prepare(r, { fake: dead });
    assert.equal(real.ok, false);
    assert.match(real.sentence, /could not check that no release of the code repository carries an APK/);
    assert.deepEqual(r.ran(), []);
    const dry = await prepare(r, { dryRun: true, fake: dead });
    assert.equal(dry.ok, true, dry.text);
    assert.match(dry.text, /skipped: could not check that no release/);
  });

  it('a dry run still fails on an APK that it can see', async () => {
    const r = repo();
    const fake = await api({ releases: [{ tag_name: 'v0.9.0', assets: [{ name: 'x.apk' }] }] });
    const result = await prepare(r, { dryRun: true, fake });
    assert.equal(result.ok, false);
    assert.deepEqual(r.ran(), []);
  });

  it('runs the steps in order and a later step is added by appending to STEPS', async () => {
    assert.deepEqual(STEPS.map((s) => s.id), ['notes', 'verify', 'build', 'plan']);
    const r = repo();
    const order = [];
    const steps = [
      { id: 'verify', title: 't', run: async () => { order.push('verify'); return null; } },
      { id: 'build', title: 't', run: async () => { order.push('build'); return 'the build broke'; } },
      { id: 'plan', title: 't', run: async () => { order.push('plan'); return null; } },
    ];
    const result = await prepare(r, { steps });
    assert.deepEqual(order, ['verify', 'build']);
    assert.equal(result.step, 'build');
  });

  it('refuses every TEST ONLY plugin key in the app before anything slow, and says where the way out is', async () => {
    const all = testKeys(REAL_ROOT).map((k) => k.keyId);
    assert.ok(all.length >= 3);
    for (const keyId of all) {
      const r = repo({ pluginKeys: appKeysText(keyId) });
      const fake = await api();
      const result = await prepare(r, { fake });
      assert.equal(result.ok, false);
      assert.equal(result.step, 'verify');
      assert.match(result.sentence, /^the app still holds the TEST ONLY plugin key .*docs\/first-party-key\.md says$/);
      assert.match(result.text, /Nothing was built\./);
      assert.deepEqual(r.ran(), []);
      assert.deepEqual(fake.requests, []);
    }
    // the same key beside a real one is still a key that everybody can sign with
    const both = repo({ pluginKeys: appKeysText(all[0]).replace('"]', '", "ed25519:11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo"]') });
    assert.match((await prepare(both, { fake: await api() })).sentence, /TEST ONLY plugin key/);
  });

  it('a dry run says that the TEST ONLY plugin key would stop a release, and goes on', async () => {
    const r = repo({ tagIt: false, pluginKeys: appKeysText(testKeys(REAL_ROOT)[0].keyId) });
    const result = await prepare(r, { dryRun: true, fake: await api() });
    assert.equal(result.ok, true, result.text);
    assert.match(result.text, /skipped: the app still holds the TEST ONLY plugin key .*docs\/first-party-key\.md says; a real run stops here/);
    assert.deepEqual(r.ran(), ALL);
  });

  it('refuses an app without a readable plugin key, in a dry run too', async () => {
    for (const pluginKeys of [null, '', '{"format": "golpo-first-party-keys", "version": 1, "keys": []}\n']) {
      for (const dryRun of [false, true]) {
        const r = repo({ pluginKeys });
        const result = await prepare(r, { dryRun, fake: await api() });
        assert.equal(result.ok, false);
        assert.match(result.sentence, /^the plugin key of the app cannot be read: .*first_party_keys\.json is missing or does not hold a public key/);
        assert.deepEqual(r.ran(), []);
      }
    }
  });

  it('refuses plugins that the owner has not signed as they are now, before anything slow, and names each; a dry run too', async () => {
    const pluginProblems = ['org.golpo.librivox: the signed package is not what the sources give now', 'org.golpo.openlibrary: signed with ed25519:x, which is not the key in the app'];
    for (const dryRun of [false, true]) {
      const r = repo({ pluginProblems, tagIt: !dryRun });
      const fake = await api();
      const result = await prepare(r, { dryRun, fake });
      assert.equal(result.ok, false);
      assert.equal(result.step, 'verify');
      assert.equal(result.sentence, `the plugins of the release bundle (app/release_plugins) are not ready for a release: ${pluginProblems.join('; ')}; the owner signs them (make sign-first-party KEY=<file>, then make bundle-plugins RELEASE=1), as docs/first-party-key.md says`);
      assert.deepEqual(r.ran(), []);
      assert.deepEqual(fake.requests, []);
    }
  });

  it('names every check once, cheap ones before the slow ones', () => {
    const ids = VERIFY_CHECKS.map((c) => c.id);
    assert.equal(new Set(ids).size, ids.length);
    assert.deepEqual(ids.slice(-4), ['make-check', 'flavour-parity', 'coverage', 'audit']);
  });

  it('picks the scenario line out of a failed run, else the last line', () => {
    assert.equal(failureLine('a\nScenario: X\nb\n'), 'Scenario: X');
    assert.equal(failureLine('a\nlast\n\n'), 'last');
    assert.equal(failureLine(''), '(it printed nothing)');
  });
});

describe('release-prepare command line', () => {
  it('reads the tag from the environment, refuses a bad DRY_RUN and a missing tag', async () => {
    const r = repo({ tagIt: false });
    const errors = [];
    const io = { write: () => {}, err: (t) => errors.push(t) };
    assert.equal(await main(['--root', r.root], {}, io), 2);
    assert.equal(await main(['--root', r.root], { GOLPO_TAG: 'v1.4.0', GOLPO_DRY_RUN: 'yes' }, io), 2);
    assert.match(errors.join(''), /DRY_RUN must be 1 or empty/);
    assert.equal(await main(['--root', r.root, '--bogus'], {}, io), 2);
    assert.equal(await main(['--root', r.root], { GOLPO_TAG: 'v1.4.0; id' }, io), 1);
  });

  it('make release-prepare hands the tag over without a shell', () => {
    const marker = join(fileURLToPath(new URL('.', import.meta.url)), 'pwned-by-tag');
    const make = spawnSync('make', ['-C', join(fileURLToPath(new URL('.', import.meta.url)), '..', '..', '..'), 'release-prepare', `TAG=v1.4.0'; touch ${marker}; '`], { encoding: 'utf8' });
    assert.notEqual(make.status, 0);
    assert.match(make.stdout + make.stderr, /is not v<major>\.<minor>\.<patch>/);
    assert.ok(!existsSync(marker));
  });
});
