// The test APK of bootstrap-foundation 7.31: the checks on a finished profile build (test-apk.mjs) against the pretend APKs of
// the build-check fixture, and the command around them (tools/android/build-test.sh) with a pretend flutter. No real build.
import assert from 'node:assert/strict';
import { chmodSync, copyFileSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { NEVER_RELEASED_FILE } from '../../release/first-party-packages.mjs';
import { main } from '../test-apk.mjs';
import { VERSIONS, createFixture, git } from './fixture.mjs';

const repo = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const fixtures = [];
after(() => fixtures.forEach((f) => f.cleanup()));

/** A fixture with a pretend open APK at `f.apk`. A pretend debug build has the empty development CA resource; a profile build has none. */
function fixture(fake = {}, { debug = false } = {}) {
  const f = createFixture();
  fixtures.push(f);
  f.sdk = join(dirname(f.root), 'sdk');
  f.apk = join(dirname(f.root), 'made.apk');
  const r = spawnSync(process.execPath, [join(repo, 'tools/build-check/test/fake-make.mjs'), 'build-android-open'], { cwd: f.root, encoding: 'utf8', env: { ...process.env, FAKE_STATE: '', FAKE: JSON.stringify({ 'build-android-open': fake }) } });
  assert.equal(r.status, 0, r.stderr);
  copyFileSync(join(f.root, 'app/build/app/outputs/flutter-apk/app-open-debug.apk'), f.apk);
  if (!debug) assert.equal(spawnSync('zip', ['-q', '-d', f.apk, 'res/raw/golpo_dev_ca.pem']).status, 0);
  f.check = (args = [f.apk, 'open']) => {
    const lines = [];
    const code = main(args, { out: (l) => lines.push(l), root: f.root, env: { ANDROID_HOME: f.sdk } });
    return { code, out: lines.join('\n') };
  };
  f.add = (name, text) => {
    const dir = join(dirname(f.root), 'more');
    mkdirSync(join(dir, dirname(name)), { recursive: true });
    writeFileSync(join(dir, name), text);
    assert.equal(spawnSync('zip', ['-q', f.apk, name], { cwd: dir }).status, 0);
  };
  return f;
}

describe('the checks on a finished test APK', () => {
  it('accepts a profile build of the edition', () => {
    const r = fixture().check();
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /id me\.nafiulis\.golpo\.open, label "Golpo Open"/);
    assert.match(r.out, /4 bundled plugin files equal the committed ones/);
    assert.match(r.out, /test apk: PASS/);
  });

  for (const [name, fake, pattern] of [
    ['the other edition', { id: 'me.nafiulis.golpo', label: 'Golpo' }, /application id is me\.nafiulis\.golpo; the open flavour's/],
    ['the device-test copy', { id: 'me.nafiulis.golpo.e2e', label: 'Golpo test' }, /device-test copy/],
    ['another label', { label: 'Golpo' }, /label is "Golpo"/],
    ['a changed plugin', { plugins: 'different' }, /differ from the committed ones/],
    ['a missing plugin', { plugins: 'missing' }, /missing from the build/],
    ['a plugin that is not committed', { plugins: 'extra' }, /not committed/],
    ['the development CA', { devSubject: true }, /development CA subject name/],
  ]) {
    it(`refuses ${name}`, () => {
      const r = fixture(fake).check();
      assert.equal(r.code, 1);
      assert.match(r.out, pattern);
      assert.match(r.out, /test apk: FAIL/);
    });
  }

  it('refuses a debug build, and the development code that only a debug build may hold', () => {
    assert.match(fixture({}, { debug: true }).check().out, /development CA raw resource/);
    const kernel = fixture();
    kernel.add('assets/flutter_assets/kernel_blob.bin', 'kernel');
    assert.match(kernel.check().out, /debug Flutter kernel/);
    const hosts = fixture();
    hosts.add('lib/arm64-v8a/libapp.so', 'x golpo-dev-hosts-enabled-d9-4f2c81 x');
    assert.match(hosts.check().out, /development hosts code path/);
  });

  it('refuses a file that is missing or no APK, and says how to use it', () => {
    const f = fixture();
    assert.equal(f.check([join(f.root, 'none.apk'), 'open']).code, 1);
    writeFileSync(f.apk, 'junk');
    assert.match(f.check().out, /not a readable zip/);
    assert.equal(f.check([f.apk]).code, 2);
    assert.equal(f.check([f.apk, 'beta']).code, 2);
  });
});

describe('make build-android-open-test', () => {
  /** A repository with the real scripts, and a flutter that "builds" f.apk. */
  function project(fake) {
    const f = fixture(fake);
    for (const p of ['tools/android', 'tools/lib', 'tools/build-check', 'tools/guardrails', 'tools/brand', 'tools/release', 'tools/audit']) {
      cpSync(join(repo, p), join(f.root, p), { recursive: true, filter: (x) => !/node_modules|[/\\]test$/.test(x) });
    }
    f.write(NEVER_RELEASED_FILE, readFileSync(join(repo, NEVER_RELEASED_FILE), 'utf8'));
    f.write('tools/versions.env', `${VERSIONS}RELEASES_REPO=example/releases\n`);
    f.write('.gitignore', 'build/\n');
    f.commit('the scripts');
    const bin = join(dirname(f.root), 'bin');
    mkdirSync(bin);
    writeFileSync(join(bin, 'flutter'), '#!/bin/sh\necho "$*" >> "$FAKE_LOG"\n[ -z "$FAKE_FAIL" ] || exit 1\nmkdir -p build/app/outputs/flutter-apk && cp "$FAKE_APK" build/app/outputs/flutter-apk/app-open-profile.apk\n');
    chmodSync(join(bin, 'flutter'), 0o755);
    f.log = join(dirname(f.root), 'log');
    f.out = join(f.root, 'build/test-apk');
    f.build = (env = {}) => {
      writeFileSync(f.log, '');
      return spawnSync('/bin/bash', [join(f.root, 'tools/android/build-test.sh'), 'open'], {
        encoding: 'utf8',
        env: { HOME: dirname(f.root), PATH: `${bin}:${dirname(process.execPath)}:/usr/bin:/bin`, ANDROID_HOME: f.sdk, FAKE_LOG: f.log, FAKE_APK: f.apk, FAKE_FAIL: '', ...env },
      });
    };
    return f;
  }

  it('builds the profile APK, checks it and names it after the edition, "test" and the commit', () => {
    const f = project();
    const r = f.build();
    assert.equal(r.status, 0, r.stdout + r.stderr);
    assert.equal(readFileSync(f.log, 'utf8'), 'build apk --profile --flavor open --dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_RELEASES_REPO=example/releases\n');
    const commit = git(f.root, 'rev-parse', '--short=12', 'HEAD').trim();
    assert.deepEqual(readdirSync(f.out), [`golpo-open-test-${commit}.apk`], 'no summary on a developer machine');
    assert.match(r.stdout, /test apk: PASS/);
  });

  it('on GitHub it also writes the summary: a test build, its hash, no key of the owner, not installable over another', () => {
    const f = project();
    const r = f.build({ GITHUB_ACTIONS: 'true' });
    assert.equal(r.status, 0, r.stdout + r.stderr);
    const text = readFileSync(join(f.out, 'summary.md'), 'utf8');
    const sum = createHash('sha256').update(readFileSync(f.apk)).digest('hex');
    for (const p of [/Golpo Open: a TEST build, not a release/, new RegExp(sum), /No secret and no key of the owner/, /cannot be installed over another build/, /also on the releases page.*pre-release/, /ran no test/]) assert.match(text, p);
    assert.equal(readFileSync(join(f.out, 'output.txt'), 'utf8'), `sha256=${sum}\n`, 'what the job prerelease compares with');
  });

  it('says in the name that tracked files were changed', () => {
    const f = project();
    f.write('app/lib/main.dart', '// changed\n');
    assert.equal(f.build().status, 0);
    assert.match(readdirSync(f.out)[0], /^golpo-open-test-[0-9a-f]{12}-changed\.apk$/);
  });

  it('a failed build or a failed check leaves no file, not even the one of an earlier build', () => {
    const f = project();
    assert.equal(f.build().status, 0);
    assert.notEqual(f.build({ FAKE_FAIL: '1' }).status, 0);
    assert.equal(existsSync(f.out), false);
    const wrong = project({ id: 'me.nafiulis.golpo.e2e', label: 'Golpo test' });
    const r = wrong.build();
    assert.notEqual(r.status, 0);
    assert.match(r.stdout, /device-test copy|application id me\.nafiulis\.golpo\.e2e/);
    assert.equal(existsSync(wrong.out), false);
  });
});
