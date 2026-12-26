// Task 2.4: the release check of the open APKs (`npm test -- apk-check`): the signing certificate against
// tools/release/signing-fingerprint.txt, the Play services listing, one application id and version code, minimum SDK 26,
// and a per-ABI APK without the libraries of another ABI. The APKs are stand-ins (android-open-fixture.mjs); the
// certificates are made-up fingerprints, no key of any kind is created.
import assert from 'node:assert/strict';
import { mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { FINGERPRINT_FILE, checkAndroidOpen, fileName, readPublishedFingerprint } from '../android-open-check.mjs';
import { tempDir, writeFour, writeManifestDump, writeRoot, writeSdk } from './android-open-fixture.mjs';

const dirs = [];
after(() => dirs.forEach((d) => rmSync(d, { recursive: true, force: true })));

const RELEASE = 'ab'.repeat(32);
const OTHER = 'cd'.repeat(32);
const signedBy = (hex, dn = 'CN=Golpo Open Test Release') => `V2 Signer: certificate DN: ${dn}\nV2 Signer: certificate SHA-256 digest: ${hex}\n`;
const colons = (hex) => hex.match(/../g).join(':').toUpperCase();

/** A set of four APKs; `fingerprint` is the content of signing-fingerprint.txt (undefined: no file). */
function setup({ fingerprint, signer, overrides = {}, dump = {} } = {}) {
  const base = tempDir();
  dirs.push(base);
  const root = join(base, 'root');
  const sdk = writeSdk(join(base, 'sdk'));
  writeRoot(root);
  if (fingerprint !== undefined) {
    mkdirSync(dirname(join(root, FINGERPRINT_FILE)), { recursive: true });
    writeFileSync(join(root, FINGERPRINT_FILE), fingerprint);
  }
  const all = signer ? Object.fromEntries(['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'].map((a) => [a, { signer, ...(overrides[a] ?? {}) }])) : overrides;
  const apks = writeFour(join(base, 'out'), { overrides: all });
  const env = { ...process.env, ANDROID_HOME: sdk, ANDROID_SDK_ROOT: '', GOLPO_MANIFEST_DUMP: writeManifestDump(join(base, 'dump.txt'), dump) };
  const check = (mode = 'release') => checkAndroidOpen({ apks, version: { name: '0.0.1-rc.1', code: 101 }, root, env, mode });
  return { base, root, apks, env, check, out: join(base, 'out') };
}
const has = (r, text) => r.problems.some((p) => p.includes(text));

describe('certificate fingerprint', () => {
  it('four APKs signed with the published certificate pass and are publishable (release mode)', () => {
    const r = setup({ fingerprint: `# the release certificate\n${colons(RELEASE)}\n`, signer: signedBy(RELEASE) }).check();
    assert.deepEqual(r.problems, []);
    assert.equal(r.publishable, true);
    assert.ok(r.notes.some((n) => n.includes(`signed with the published certificate ${colons(RELEASE)}`)));
  });
  it('one APK with a wrong certificate fails, naming the file and both fingerprints', () => {
    const r = setup({ fingerprint: RELEASE, signer: signedBy(RELEASE), overrides: { 'armeabi-v7a': { signer: signedBy(OTHER) } } }).check();
    assert.ok(has(r, `armeabi-v7a.apk: signed with certificate ${colons(OTHER)}, not the published ${colons(RELEASE)}`));
    assert.equal(r.publishable, false);
  });
  it('a debug-signed APK in release mode fails', () => {
    const r = setup({ fingerprint: RELEASE }).check();
    assert.ok(has(r, 'signed with the Android debug key; a release is never signed with it'));
    assert.ok(has(r, 'not the published'));
    assert.equal(r.publishable, false);
  });
  it('without signing-fingerprint.txt a release is refused and the placeholder says so', () => {
    const release = setup({ signer: signedBy(RELEASE) }).check('release');
    assert.ok(has(release, 'tools/release/signing-fingerprint.txt does not exist: there is no published certificate fingerprint'));
    assert.equal(release.publishable, false);
    const placeholder = setup().check('placeholder');
    assert.deepEqual(placeholder.problems, []);
    assert.equal(placeholder.publishable, false);
    assert.ok(placeholder.notes.some((n) => n.startsWith('PLACEHOLDER:') && n.includes('does not exist') && n.includes('not publishable')));
  });
  it('an empty or comment-only file counts as no fingerprint', () => {
    for (const fingerprint of ['', '\n  \n# the owner adds the fingerprint here\n']) {
      const s = setup({ fingerprint, signer: signedBy(RELEASE) });
      const r = s.check('release');
      assert.ok(has(r, 'signing-fingerprint.txt is empty'), fingerprint);
      assert.equal(r.publishable, false);
      assert.ok(s.check('placeholder').notes.some((n) => n.startsWith('PLACEHOLDER:') && n.includes('is empty')));
    }
  });
  it('a malformed fingerprint is a problem in both modes', () => {
    const s = setup({ fingerprint: 'not a fingerprint\n' });
    for (const mode of ['release', 'placeholder']) assert.ok(has(s.check(mode), 'does not hold a SHA-256 fingerprint'), mode);
  });
  it('a placeholder build with a published fingerprint says the debug key does not match it', () => {
    const r = setup({ fingerprint: RELEASE }).check('placeholder');
    assert.deepEqual(r.problems, []);
    assert.equal(r.publishable, false);
    assert.ok(r.notes.some((n) => n.startsWith('PLACEHOLDER: the files carry the debug key')));
  });
  it('reads the file with colons, spaces, upper case and comments', () => {
    const root = tempDir();
    dirs.push(root);
    mkdirSync(join(root, 'tools/release'), { recursive: true });
    writeFileSync(join(root, FINGERPRINT_FILE), `# comment\n\n${colons(RELEASE).replaceAll(':', ' ')}\nignored second line\n`);
    const read = readPublishedFingerprint(root);
    assert.equal(read.state, 'ok');
    assert.equal(read.fingerprint, RELEASE);
  });
});

describe('Play services dependencies', () => {
  it('optional and listed with their feature: a note names the feature', () => {
    const r = setup().check('placeholder');
    assert.deepEqual(r.problems, []);
    assert.ok(r.notes.some((n) => n.startsWith('Play services: nothing required') && n.includes('play-services-cast-framework (Cast)')));
  });
  it('a required Google library in the manifest fails', () => {
    const r = setup({ dump: { required: true } }).check('placeholder');
    assert.ok(has(r, 'the manifest requires com.google.android.gms'));
  });
  it('a Play services content provider fails', () => {
    const r = setup({ dump: { provider: true } }).check('placeholder');
    assert.ok(has(r, 'content provider com.google.firebase.provider.FirebaseInitProvider'));
  });
  it('a declared library that is not listed with its feature fails', () => {
    const s = setup();
    writeFileSync(join(s.root, 'app/android/app/build.gradle.kts'), 'dependencies {\n    implementation("com.google.android.gms:play-services-cast-framework:22.3.1")\n    implementation("com.google.android.gms:play-services-maps:19.0.0")\n}\n');
    assert.ok(has(s.check('placeholder'), 'com.google.android.gms:play-services-maps is declared'));
  });
  it('a missing script is a problem, not a pass', () => {
    const s = setup();
    rmSync(join(s.root, 'tools/android/check-play-services.sh'));
    assert.ok(has(s.check('placeholder'), 'check-play-services.sh is missing'));
  });
});

describe('identity, minimum SDK, one ABI per APK', () => {
  it('a version code that disagrees fails (the one fixed APK among four)', () => {
    const r = setup({ overrides: { x86_64: { code: 102 } } }).check('placeholder');
    assert.ok(has(r, 'x86_64.apk: version code is 102; the computed one is 101'));
    assert.ok(has(r, 'the APKs disagree on versionCode'));
  });
  it('another application id fails', () => {
    assert.ok(has(setup({ overrides: { universal: { appId: 'me.nafiulis.golpo' } } }).check('placeholder'), 'disagree on appId'));
  });
  it('minimum SDK other than 26 fails', () => {
    assert.ok(has(setup({ overrides: { 'arm64-v8a': { minSdk: 24 } } }).check('placeholder'), 'minimum SDK is 24; it should be 26'));
  });
  it('the Gradle leftovers (libdartjni.so, libdatastore_shared_counter.so of the other ABIs) are a problem', () => {
    const s = setup();
    const file = join(s.out, fileName('0.0.1-rc.1', 'arm64-v8a'));
    const dir = tempDir();
    dirs.push(dir);
    for (const abi of ['armeabi-v7a', 'x86_64']) {
      mkdirSync(join(dir, 'lib', abi), { recursive: true });
      for (const lib of ['libdartjni.so', 'libdatastore_shared_counter.so']) writeFileSync(join(dir, 'lib', abi, lib), 'x');
    }
    spawnSync('zip', ['-q', '-r', file, 'lib'], { cwd: dir });
    const r = s.check('placeholder');
    assert.ok(has(r, 'arm64-v8a.apk: holds lib/armeabi-v7a/ (libdartjni.so, libdatastore_shared_counter.so); a per-ABI APK must hold [arm64-v8a] only'));
    assert.ok(has(r, 'holds lib/x86_64/'));
  });
  it('the universal APK keeps all three ABIs and passes', () => {
    assert.deepEqual(setup().check('placeholder').problems, []);
  });
});
