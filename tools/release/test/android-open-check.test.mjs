import assert from 'node:assert/strict';
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import {
  CHECKS, NOTE_NAME, PLACEHOLDER_PREFIX, SHIPPED_ABIS, UNIVERSAL, checkAndroidOpen, fileName, noteText,
} from '../android-open-check.mjs';
import { tempDir, writeFour, writeManifestDump, writeRoot, writeSdk } from './android-open-fixture.mjs';

const dirs = [];
const setup = (options) => {
  const base = tempDir();
  dirs.push(base);
  const root = join(base, 'root');
  const sdk = writeSdk(join(base, 'sdk'));
  writeRoot(root);
  const out = join(base, 'out');
  const apks = writeFour(out, options);
  const env = { ...process.env, ANDROID_HOME: sdk, ANDROID_SDK_ROOT: '', GOLPO_MANIFEST_DUMP: writeManifestDump(join(base, 'manifest-dump.txt')) };
  const check = (extra = {}) => checkAndroidOpen({ apks, version: { name: '0.0.1-rc.1', code: 101 }, root, env, ...extra });
  return { base, root, sdk, out, apks, env, check };
};
after(() => dirs.forEach((d) => rmSync(d, { recursive: true, force: true })));
const has = (r, text) => r.problems.some((p) => p.includes(text));

describe('four good APKs', () => {
  it('pass with no problem and say what they checked', () => {
    const { check } = setup();
    const r = check();
    assert.deepEqual(r.problems, []);
    assert.ok(r.notes.some((n) => n.includes('four APKs: universal and one per ABI')));
    assert.ok(r.notes.some((n) => n.includes('me.nafiulis.golpo.open, version 0.0.1-rc.1, code 101')));
    assert.ok(r.notes.some((n) => n.includes('signed with the DEBUG key (placeholder')));
    assert.ok(r.notes.some((n) => n.includes('survive shrinking')));
    assert.equal(r.files.length, 4);
  });
  it('are named so they can never be mistaken for release assets', () => {
    assert.equal(fileName('1.4.0', UNIVERSAL), 'PLACEHOLDER-DEBUG-SIGNED-golpo-open-1.4.0-universal.apk');
    assert.ok(!/^golpo-open-/.test(fileName('1.4.0', 'x86_64')));
    assert.ok(noteText({ name: '1.4.0', code: 1040099, files: [] }).startsWith('THESE FILES ARE NOT FOR PUBLISHING.'));
  });
});

describe('the four files', () => {
  it('a missing file is named', () => {
    const { apks, root, env } = setup();
    const r = checkAndroidOpen({ apks: apks.filter((a) => a.abi !== 'x86_64'), version: { name: '0.0.1-rc.1', code: 101 }, root, env });
    assert.ok(has(r, 'the x86_64 APK is missing'));
  });
  it('a file that does not exist is a problem, not a crash', () => {
    const { apks, root, env } = setup();
    const r = checkAndroidOpen({ apks: [...apks, { abi: 'x86', file: join(root, 'nope.apk') }], version: { name: '0.0.1-rc.1', code: 101 }, root, env });
    assert.ok(has(r, 'the file does not exist'));
  });
});

describe('one identity', () => {
  it('one APK with another version code fails, naming it', () => {
    const { check } = setup({ overrides: { 'armeabi-v7a': { code: 102 } } });
    const r = check();
    assert.ok(has(r, 'armeabi-v7a.apk: version code is 102; the computed one is 101'));
    assert.ok(has(r, 'the APKs disagree on versionCode'));
  });
  it('one APK with another application id or version name fails', () => {
    const { check } = setup({ overrides: { x86_64: { appId: 'me.nafiulis.golpo', name: '0.0.1' } } });
    const r = check();
    assert.ok(has(r, 'application id is me.nafiulis.golpo'));
    assert.ok(has(r, 'the APKs disagree on appId'));
    assert.ok(has(r, 'version name is 0.0.1'));
  });
  it('the test copy and its label are refused', () => {
    const { check } = setup({ overrides: { universal: { appId: 'me.nafiulis.golpo.e2e', label: 'Golpo test' } } });
    const r = check();
    assert.ok(has(r, 'device-test copy'));
  });
});

describe('ABIs, SDK, debuggable', () => {
  it('a per-ABI APK holds exactly its ABI', () => {
    const { check } = setup({ overrides: { 'arm64-v8a': { abis: ['arm64-v8a', 'x86_64'] } } });
    assert.ok(has(check(), 'must hold [arm64-v8a] only'));
  });
  it('the universal APK holds the three shipped ABIs', () => {
    const { check } = setup({ overrides: { universal: { abis: ['arm64-v8a'] } } });
    assert.ok(has(check(), 'holds no lib/armeabi-v7a/'));
  });
  it('a library of another ABI in a per-ABI APK is refused, even a small third-party one', () => {
    const { out, check } = setup();
    const file = join(out, fileName('0.0.1-rc.1', 'x86_64'));
    const dir = tempDir();
    dirs.push(dir);
    mkdirSync(join(dir, 'lib/arm64-v8a'), { recursive: true });
    writeFileSync(join(dir, 'lib/arm64-v8a/libdartjni.so'), 'x');
    spawnSync('zip', ['-q', '-r', file, 'lib'], { cwd: dir });
    const r = check();
    assert.ok(has(r, 'x86_64.apk: holds lib/arm64-v8a/ (libdartjni.so); a per-ABI APK must hold [x86_64] only'));
  });
  it('minimum SDK 26 only', () => {
    const { check } = setup({ overrides: { universal: { minSdk: 24 } } });
    assert.ok(has(check(), 'minimum SDK is 24; it should be 26'));
  });
  it('a debuggable application fails', () => {
    const { check } = setup({ overrides: { 'x86_64': { debuggable: true } } });
    assert.ok(has(check(), 'the application is debuggable'));
  });
});

describe('placeholder signing', () => {
  it('a signature that does not verify fails', () => {
    const { check } = setup({ overrides: { universal: { signerExit: 1, signer: 'DOES NOT VERIFY\n' } } });
    assert.ok(has(check(), 'the signature does not verify'));
  });
  it('a certificate that is not the debug key fails: this command never signs with anything else', () => {
    const { check } = setup({ overrides: { universal: { signer: 'V2 Signer: certificate DN: CN=Somebody Else\nV2 Signer: certificate SHA-256 digest: ab12\n' } } });
    const r = check();
    assert.ok(has(r, 'not by the debug key'));
    assert.ok(has(r, 'not all signed by one certificate'));
  });
  it('a file that is not zip-aligned fails', () => {
    const { check } = setup({ overrides: { universal: { aligned: false } } });
    assert.ok(has(check(), 'not zip-aligned'));
  });
});

describe('shrinking (R8)', () => {
  it('a class looked up by name that is gone fails', () => {
    const { check } = setup({ overrides: { universal: { lose: ['me.nafiulis.golpo.downloads.TransferWorker'] } } });
    assert.ok(has(check(), 'gone or renamed: me.nafiulis.golpo.downloads.TransferWorker'));
  });
  it('a manifest component that is gone fails', () => {
    const { check } = setup({ overrides: { universal: { lose: ['com.ryanheise.audioservice.AudioService'] } } });
    assert.ok(has(check(), 'com.ryanheise.audioservice.AudioService'));
  });
  it('a platform channel name that is gone fails', () => {
    const { check } = setup({ overrides: { 'arm64-v8a': { loseChannel: 'me.nafiulis.golpo/cast' } } });
    assert.ok(has(check(), 'platform channel names are gone from the code: me.nafiulis.golpo/cast'));
  });
  it('a native library that is gone fails', () => {
    const { out, check } = setup();
    spawnSync('zip', ['-q', '-d', join(out, fileName('0.0.1-rc.1', 'x86_64')), 'lib/x86_64/libquickjs.so']);
    assert.ok(has(check(), 'lib/x86_64/ lacks libquickjs.so'));
  });
});

describe('no development trust, bundled plugins', () => {
  it('the development hosts marker in the code fails', () => {
    const { check } = setup({ overrides: { universal: { extraDex: 'golpo-dev-hosts-enabled-d9-4f2c81' } } });
    assert.ok(has(check(), 'development trust'));
  });
  it('a debug kernel fails (the artefact is not a release build)', () => {
    const { check } = setup({ overrides: { universal: { kernel: true } } });
    assert.ok(has(check(), 'debug Flutter kernel'));
  });
  it('a plugin of development builds fails', () => {
    const { check } = setup({ overrides: { universal: { plugin: 'org.golpo.gutenberg.golpo' } } });
    assert.ok(has(check(), 'org.golpo.gutenberg.golpo is in the release build but not in app/release_plugins'));
    assert.ok(has(check(), 'plugin that no finished version has'));
  });
  it('a list of plugins that differs from the committed one fails', () => {
    const { check } = setup({ overrides: { universal: { pluginText: 'changed' } } });
    assert.ok(has(check(), 'index.json in the release build is not the one of app/release_plugins'));
  });
});

describe('structure for task 2.4', () => {
  it('further checks are appended to the list and see every file', () => {
    const { check } = setup();
    const seen = [];
    const certificate = (ctx) => {
      seen.push(ctx.files.length);
      ctx.problem('certificate comparison would go here');
    };
    const r = check({ checks: [...CHECKS, certificate] });
    assert.deepEqual(seen, [4]);
    assert.ok(has(r, 'certificate comparison would go here'));
  });
});

describe('the command line', () => {
  const cli = (setupResult, extra = []) => spawnSync(process.execPath, [
    join(import.meta.dirname, '..', 'android-open-check.mjs'), '--dir', setupResult.out, '--name', '0.0.1-rc.1', '--code', '101', '--root', setupResult.root, ...extra,
  ], { encoding: 'utf8', env: setupResult.env });
  it('prints name, size and SHA-256, writes the note and exits 0', () => {
    const s = setup();
    const r = cli(s);
    assert.equal(r.status, 0, r.stdout + r.stderr);
    for (const a of s.apks) assert.ok(r.stdout.includes(a.file.split('/').pop()));
    assert.match(r.stdout, /bytes {2}universal {2}SHA-256 [0-9a-f]{64}/);
    const note = readFileSync(join(s.out, NOTE_NAME), 'utf8');
    assert.match(note, /NOT FOR PUBLISHING/);
    assert.match(note, /debug key/i);
    assert.ok(readdirSync(s.out).every((n) => n.startsWith(PLACEHOLDER_PREFIX) || n === NOTE_NAME));
  });
  it('exits 1 with the problems and writes no note', () => {
    const s = setup({ overrides: { universal: { code: 7 } } });
    const r = cli(s);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /FAIL .*version code is 7/);
    assert.ok(!existsSync(join(s.out, NOTE_NAME)));
  });
  it('refuses a stray file in the folder', () => {
    const s = setup();
    spawnSync('touch', [join(s.out, 'golpo-open-0.0.1-rc.1-universal.apk')]);
    const r = cli(s);
    assert.equal(r.status, 1);
    assert.match(r.stdout, /an unexpected file/);
  });
  it('exits 2 without the arguments', () => {
    assert.equal(spawnSync(process.execPath, [join(import.meta.dirname, '..', 'android-open-check.mjs')], { encoding: 'utf8' }).status, 2);
  });
});
