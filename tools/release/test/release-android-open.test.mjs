// `make release-android-open` (task 2.3) against stand-ins: a fake flutter that writes stand-in APKs, a fake Android SDK,
// a copy of the scripts in a throwaway repository. No Gradle and no real build; the real run is made by hand.
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { createCommandFixture, runCommand } from './android-open-fixture.mjs';

const fixtures = [];
const fixture = () => {
  const f = createCommandFixture();
  fixtures.push(f);
  spawnSync('git', ['init', '-q'], { cwd: f.root });
  return f;
};
after(() => fixtures.forEach((f) => f.cleanup()));

const release = runCommand;
const calls = (f) => readFileSync(f.calls, 'utf8').split('\n').filter(Boolean);
const outFiles = (f) => (existsSync(f.out) ? readdirSync(f.out).sort() : []);

describe('a good run', () => {
  const f = fixture();
  const r = release(f, ['v0.0.1-rc.1']);
  it('builds four APKs, each by its own build with its own target platform', () => {
    assert.equal(r.code, 0, r.out);
    const log = calls(f);
    assert.equal(log.length, 4);
    const platforms = log.map((l) => /--target-platform (\S+)/.exec(l)[1]);
    assert.deepEqual(platforms, ['android-arm,android-arm64,android-x64', 'android-arm64', 'android-arm', 'android-x64']);
    for (const l of log) {
      assert.match(l, /^build apk --release --flavor open /);
      assert.match(l, /--dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false --dart-define=GOLPO_RELEASES_REPO=example\/releases/);
      assert.match(l, /--build-name 0\.0\.1-rc\.1 --build-number 101$/);
      assert.ok(!l.includes('--split-per-abi'));
    }
  });
  it('leaves the four placeholder files and the note, nothing else', () => {
    assert.deepEqual(outFiles(f), [
      'PLACEHOLDER-DEBUG-SIGNED-golpo-open-0.0.1-rc.1-arm64-v8a.apk',
      'PLACEHOLDER-DEBUG-SIGNED-golpo-open-0.0.1-rc.1-armeabi-v7a.apk',
      'PLACEHOLDER-DEBUG-SIGNED-golpo-open-0.0.1-rc.1-universal.apk',
      'PLACEHOLDER-DEBUG-SIGNED-golpo-open-0.0.1-rc.1-x86_64.apk',
      'README-NOT-PUBLISHABLE.txt',
    ]);
    assert.match(readFileSync(join(f.out, 'README-NOT-PUBLISHABLE.txt'), 'utf8'), /NOT FOR PUBLISHING/);
  });
  it('prints name, size and SHA-256 of every file, and says they are placeholders', () => {
    assert.equal((r.out.match(/bytes {2}\S+ {2}SHA-256 [0-9a-f]{64}/g) ?? []).length, 4);
    assert.match(r.out, /PLACEHOLDER build \(debug key, not publishable\)/);
    assert.match(r.out, /version 0\.0\.1-rc\.1, version code 101/);
  });
  it('creates no git tag', () => {
    assert.equal(spawnSync('git', ['tag'], { cwd: f.root, encoding: 'utf8' }).stdout, '');
  });
  it('writes no key and no keystore anywhere', () => {
    const found = spawnSync('find', [f.root, '-name', '*.jks', '-o', '-name', '*.keystore', '-o', '-name', '*.pem', '-o', '-name', 'key.properties'], { encoding: 'utf8' }).stdout;
    assert.equal(found.trim(), '');
  });
});

describe('refusals before any build', () => {
  const refused = (args, env, pattern) => {
    const f = fixture();
    const r = release(f, args, env);
    assert.equal(r.code, 2, r.out);
    assert.match(r.out, pattern);
    assert.equal(calls(f).length, 0, 'nothing was built');
    return f;
  };
  it('no tag', () => {
    refused([], {}, /no tag; usage: make release-android-open TAG=v1\.4\.0/);
  });
  it('a malformed tag', () => {
    refused(['1.4.0'], {}, /no valid version from the tag '1\.4\.0'/);
    refused(['v1.4'], {}, /nothing was built/);
  });
  it('a version code that does not exceed the released ones', () => {
    const f = fixture();
    mkdirSync(join(f.base, 'checksums/1.4.0/x'), { recursive: true });
    const r = release(f, ['v1.3.9', join(f.base, 'checksums')]);
    assert.equal(r.code, 2);
    assert.match(r.out, /not greater than the highest released code/);
    assert.equal(calls(f).length, 0);
  });
  it('the container: the podman path waits for bootstrap 3.11', () => {
    refused(['v0.0.1-rc.1'], { GOLPO_IN_CONTAINER: '1' }, /podman path is not available yet: it waits for bootstrap-foundation task 3\.11/);
  });
  it('an earlier result is not left behind by a refusal either', () => {
    const f = fixture();
    mkdirSync(f.out, { recursive: true });
    writeFileSync(join(f.out, 'PLACEHOLDER-DEBUG-SIGNED-golpo-open-0.0.0-universal.apk'), 'old');
    const r = release(f, []);
    assert.equal(r.code, 2);
    assert.deepEqual(outFiles(f), []);
  });
});

describe('failures leave nothing that looks like a result', () => {
  const old = (f) => {
    mkdirSync(f.out, { recursive: true });
    writeFileSync(join(f.out, 'PLACEHOLDER-DEBUG-SIGNED-golpo-open-0.0.0-universal.apk'), 'older result');
  };
  it('a failed build empties the folder', () => {
    const f = fixture();
    old(f);
    const r = release(f, ['v0.0.1-rc.1'], { FAKE_FAIL_ON: 'android-arm' });
    assert.equal(r.code, 1);
    assert.match(r.out, /the armeabi-v7a build failed/);
    assert.match(r.out, /no result: .* is empty/);
    assert.deepEqual(outFiles(f), []);
    assert.equal(calls(f).length, 3, 'it stops at the failed build');
  });
  it('a build that leaves no APK fails and empties the folder', () => {
    const f = fixture();
    old(f);
    const r = release(f, ['v0.0.1-rc.1'], { FAKE_NO_APK: '1' });
    assert.equal(r.code, 1);
    assert.match(r.out, /left no APK/);
    assert.deepEqual(outFiles(f), []);
  });
  it('a check that fails (one version code differs) removes all four APKs', () => {
    const f = fixture();
    const r = release(f, ['v0.0.1-rc.1'], { FAKE_FAULT_ON: 'android-x64', FAKE_FAULT: JSON.stringify({ code: 999 }) });
    assert.equal(r.code, 1);
    assert.match(r.out, /FAIL .*x86_64\.apk: version code is 999; the computed one is 101/);
    assert.match(r.out, /these APKs are not a result/);
    assert.deepEqual(outFiles(f), []);
  });
  it('a shrinking loss is caught by the command', () => {
    const f = fixture();
    const r = release(f, ['v0.0.1-rc.1'], { FAKE_FAULT_ON: 'android-arm64', FAKE_FAULT: JSON.stringify({ lose: ['me.nafiulis.golpo.downloads.TransferWorker'] }) });
    assert.equal(r.code, 1);
    assert.match(r.out, /gone or renamed: me\.nafiulis\.golpo\.downloads\.TransferWorker/);
    assert.deepEqual(outFiles(f), []);
  });
});

describe('a second run starts from an empty folder', () => {
  it('removes what an earlier run left', () => {
    const f = fixture();
    assert.equal(release(f, ['v0.0.1-rc.1']).code, 0);
    assert.equal(release(f, ['v0.0.2-rc.1']).code, 0);
    assert.ok(outFiles(f).every((n) => n.includes('0.0.2-rc.1') || n.startsWith('README')), outFiles(f).join());
    assert.equal(outFiles(f).length, 5);
  });
});
