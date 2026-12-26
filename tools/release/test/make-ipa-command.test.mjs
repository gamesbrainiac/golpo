// `make release-ios-open` (task 3.2) against stand-ins: a fake flutter that writes a stand-in Runner.app, fake xcodebuild,
// xcrun, strip, codesign and uname, a copy of the scripts in a throwaway repository. No Xcode and no real build: the real
// run is made by hand on the Mac. The check on the finished IPA has its own tests (make-ipa.test.mjs).
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { readZip } from '../ipa-zip.mjs';
import { createIpaCommandFixture, runIpaCommand } from './make-ipa-fixture.mjs';

const fixtures = [];
const fixture = () => {
  const f = createIpaCommandFixture();
  fixtures.push(f);
  spawnSync('git', ['init', '-q'], { cwd: f.root });
  return f;
};
after(() => fixtures.forEach((f) => f.cleanup()));

const calls = (f) => readFileSync(f.calls, 'utf8').split('\n').filter(Boolean);
const outFiles = (f) => (existsSync(f.out) ? readdirSync(f.out).sort() : []);
const IPA = 'golpo-open-0.0.1-rc.1.ipa';

describe('a good run', () => {
  const f = fixture();
  const r = runIpaCommand(f, ['v0.0.1-rc.1']);
  it('builds once, a release build of the open flavour without codesigning, with the computed version', () => {
    assert.equal(r.code, 0, r.out);
    const builds = calls(f).filter((l) => l.startsWith('build ios'));
    assert.equal(builds.length, 1);
    assert.match(builds[0], /^build ios --release --flavor open --no-codesign /);
    assert.match(builds[0], /--dart-define=GOLPO_FLAVOUR=open --dart-define=GOLPO_STORE_SAFE=false --dart-define=GOLPO_RELEASES_REPO=example\/releases/);
    assert.match(builds[0], /--build-name 0\.0\.1-rc\.1 --build-number 101$/);
  });
  it('strips the debug map of both executables and takes nothing else away', () => {
    const tools = calls(f).filter((l) => /^(strip|codesign)/.test(l));
    assert.equal(tools.length, 2);
    assert.ok(tools.every((l) => l.startsWith('strip -S ')));
  });
  it('leaves the IPA and the build record, nothing else', () => {
    assert.deepEqual(outFiles(f), ['BUILD-RECORD.json', IPA]);
    assert.ok(!existsSync(join(f.root, 'build/release/ios-open-stage')), 'the working copy is gone');
  });
  it('packs Payload/Runner.app', () => {
    const zip = readZip(readFileSync(join(f.out, IPA)));
    assert.equal(zip.entries[0].name, 'Payload/');
    assert.ok(zip.entries.every((e) => e.name.startsWith('Payload/Runner.app/') || e.name === 'Payload/' || e.name === 'Payload/Runner.app/'));
  });
  it('records the SHA-256 of the IPA in the format of the Android command, and that this source (no commit) cannot be signed', () => {
    const record = JSON.parse(readFileSync(join(f.out, 'BUILD-RECORD.json'), 'utf8'));
    assert.deepEqual([record.format, record.versionName, record.versionCode, record.commit, record.clean], [1, '0.0.1-rc.1', 101, null, false]);
    assert.deepEqual(Object.keys(record.files), [IPA]);
    assert.ok(r.out.includes(record.files[IPA]));
  });
  it('prints the size and SHA-256, the checks and that it is unsigned', () => {
    assert.match(r.out, /bytes {2}SHA-256 [0-9a-f]{64}/);
    assert.match(r.out, /ipa-check: PASS/);
    assert.match(r.out, /CANNOT BE STRIPPED: Frameworks\/App\.framework\/App holds file:\/\//);
    assert.match(r.out, /UNSIGNED build for people to sign themselves/);
    assert.match(r.out, /version 0\.0\.1-rc\.1, build number 101/);
  });
  it('creates no git tag', () => {
    assert.equal(spawnSync('git', ['tag'], { cwd: f.root, encoding: 'utf8' }).stdout, '');
  });
  it('is the same bytes when it is run again', () => {
    const first = readFileSync(join(f.out, IPA));
    assert.equal(runIpaCommand(f, ['v0.0.1-rc.1']).code, 0);
    assert.ok(first.equals(readFileSync(join(f.out, IPA))));
  });
});

describe('a signature the build left is taken off', () => {
  it('a framework with an ad hoc signature: the signature and its _CodeSignature folder go', () => {
    const f = fixture();
    const r = runIpaCommand(f, ['v0.0.1-rc.1'], { FAKE_APP: JSON.stringify({ flutterSig: 'adhoc', signedFrameworks: true }) });
    assert.equal(r.code, 0, r.out);
    assert.ok(calls(f).some((l) => /^codesign --remove-signature .*Flutter\.framework\/Flutter$/.test(l)));
    assert.match(r.out, /removed the signature of Frameworks\/Flutter\.framework\/Flutter/);
    assert.match(r.out, /deleted Frameworks\/Flutter\.framework\/_CodeSignature/);
  });
  it('the paths of this Mac in the debug map: stripped', () => {
    const f = fixture();
    const r = runIpaCommand(f, ['v0.0.1-rc.1'], { FAKE_APP: JSON.stringify({ runnerTrailing: '\0DEBUGMAP/Users/builder/Library/Developer/Xcode/DerivedData/x\0' }) });
    assert.equal(r.code, 0, r.out);
    assert.doesNotMatch(r.out, /FAIL/);
  });
});

describe('refusals before any build', () => {
  const refused = (args, env, pattern) => {
    const f = fixture();
    const r = runIpaCommand(f, args, env);
    assert.equal(r.code, 2, r.out);
    assert.match(r.out, pattern);
    assert.equal(calls(f).length, 0, 'nothing was built');
    assert.deepEqual(outFiles(f), []);
    return f;
  };
  it('no tag', () => {
    refused([], {}, /no tag; usage: make release-ios-open TAG=v1\.4\.0/);
  });
  it('a malformed tag', () => {
    refused(['1.4.0'], {}, /no valid version from the tag '1\.4\.0'/);
    refused(['v1.4'], {}, /nothing was built/);
  });
  it('a version code that does not exceed the released ones', () => {
    const f = fixture();
    mkdirSync(join(f.base, 'checksums/1.4.0/x'), { recursive: true });
    const r = runIpaCommand(f, ['v1.3.9', join(f.base, 'checksums')]);
    assert.equal(r.code, 2);
    assert.match(r.out, /not greater than the highest released code/);
    assert.equal(calls(f).length, 0);
  });
  it('the container', () => {
    refused(['v0.0.1-rc.1'], { GOLPO_IN_CONTAINER: '1' }, /cannot run in the container/);
  });
  it('a host that is not a Mac', () => {
    refused(['v0.0.1-rc.1'], { FAKE_UNAME: 'Linux' }, /this host is Linux; an iOS build needs macOS with Xcode/);
  });
  it('no Xcode', () => {
    refused(['v0.0.1-rc.1'], { FAKE_NO_XCODE: '1' }, /Xcode is not installed or not selected/);
  });
  it('a licence that is not accepted', () => {
    refused(['v0.0.1-rc.1'], { FAKE_NO_LICENCE: '1' }, /Xcode licence is not accepted/);
  });
  it('no iOS device SDK', () => {
    refused(['v0.0.1-rc.1'], { FAKE_NO_SDK: '1' }, /no iOS device SDK installed/);
  });
  it('an earlier result is not left behind by a refusal either', () => {
    const f = fixture();
    mkdirSync(f.out, { recursive: true });
    writeFileSync(join(f.out, 'golpo-open-0.0.0.ipa'), 'old');
    const r = runIpaCommand(f, []);
    assert.equal(r.code, 2);
    assert.deepEqual(outFiles(f), []);
  });
});

describe('failures leave nothing that looks like a result', () => {
  const old = (f) => {
    mkdirSync(f.out, { recursive: true });
    writeFileSync(join(f.out, 'golpo-open-0.0.0.ipa'), 'older result');
  };
  const failed = (env, pattern, code = 1) => {
    const f = fixture();
    old(f);
    const r = runIpaCommand(f, ['v0.0.1-rc.1'], env);
    assert.equal(r.code, code, r.out);
    assert.match(r.out, pattern);
    assert.match(r.out, /no result: .* is empty, no IPA of this run exists/);
    assert.deepEqual(outFiles(f), []);
    assert.ok(!existsSync(join(f.root, 'build/release/ios-open-stage')));
    return r;
  };
  it('a failed build (the message of the tool is shown, for example a signing team that is asked for)', () => {
    failed({ FAKE_FAIL: '1' }, /Xcode build failed: no signing team[\s\S]*the build failed/);
  });
  it('a build that leaves no app', () => {
    failed({ FAKE_NO_APP: '1' }, /the build left no app at/);
  });
  it('a strip that fails', () => {
    failed({ FAKE_STRIP_FAILS: '1' }, /strip -S .* failed/);
  });
  it('a signature that the tool could not take off', () => {
    failed({ FAKE_APP: JSON.stringify({ flutterSig: 'team' }), FAKE_CODESIGN_NOOP: '1' }, /FAIL {2}.*Flutter\.framework\/Flutter: carries the team id ABCDE12345[\s\S]*1 problem\(s\); this IPA is not a result/);
  });
  it('a bundle id of the store edition', () => {
    failed({ FAKE_APP: JSON.stringify({ appId: 'me.nafiulis.golpo' }) }, /does not end in \.open/);
  });
  it('a provisioning profile in the bundle', () => {
    failed({ FAKE_APP: JSON.stringify({ extra: { 'embedded.mobileprovision': 'x' } }) }, /embedded\.mobileprovision: a signing artefact/);
  });
  it('a path of this Mac the strip could not remove', () => {
    failed({ FAKE_APP: JSON.stringify({ runnerTrailing: '\0DEBUGMAP/Users/builder/Library/Developer/Xcode/DerivedData/x\0' }), FAKE_STRIP_NOOP: '1' }, /Runner: holds DEBUGMAP\/Users\/builder\/Library\/Developer\/Xcode\/DerivedData\/x, Xcode's build folder of this Mac/);
  });
  it('a simulator binary', () => {
    failed({ FAKE_APP: JSON.stringify({ platform: 7 }) }, /Runner: built for iOS simulator/);
  });
});
