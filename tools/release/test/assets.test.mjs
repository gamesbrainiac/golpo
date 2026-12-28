import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, describe, it } from 'node:test';
import { FINGERPRINT_FILE, NOTE_NAME, PLACEHOLDER_PREFIX } from '../android-open-check.mjs';
import {
  AssetError, GUIDE_URL, apkNames, assetName, checkChecksums, generateChecksums, ipaName, main, releaseNotes, stageAssets,
} from '../assets.mjs';

const script = join(dirname(fileURLToPath(import.meta.url)), '..', 'assets.mjs');
const dirs = [];
const temp = () => {
  const d = mkdtempSync(join(tmpdir(), 'golpo-assets-'));
  dirs.push(d);
  return d;
};
after(() => dirs.forEach((d) => rmSync(d, { recursive: true, force: true })));

// Obviously made-up values; nothing here is a key, a certificate or a real fingerprint.
const MADE_UP = 'ab'.repeat(32);
const V = '1.4.0';
const fakeCheck = (publishable = true) => () => ({ publishable, problems: publishable ? [] : ['the certificate is not the published one'], notes: [], files: [] });
const folder = (version = V) => {
  const dir = temp();
  for (const n of [...apkNames(version), ipaName(version)]) writeFileSync(join(dir, n), `made-up bytes of ${n}`);
  return dir;
};
const sums = (dir, version = V) => generateChecksums({ dir, version, root: dir, check: fakeCheck() });
const refusedWith = (fn, text) => assert.throws(fn, (e) => e instanceof AssetError && e.problems.some((p) => p.includes(text)), text);
const rootWith = (fingerprint) => {
  const root = temp();
  if (fingerprint !== undefined) {
    mkdirSync(join(root, 'tools/release'), { recursive: true });
    writeFileSync(join(root, FINGERPRINT_FILE), fingerprint);
  }
  return root;
};

describe('naming', () => {
  it('follows the pattern for every ABI', () => {
    assert.equal(assetName('1.4.0', 'universal'), 'golpo-open-1.4.0-universal.apk');
    assert.deepEqual(apkNames('1.5.0-rc.1'), [
      'golpo-open-1.5.0-rc.1-universal.apk', 'golpo-open-1.5.0-rc.1-arm64-v8a.apk',
      'golpo-open-1.5.0-rc.1-armeabi-v7a.apk', 'golpo-open-1.5.0-rc.1-x86_64.apk',
    ]);
  });
  it('refuses an unknown ABI, a "v" or a malformed version, and anything placeholder', () => {
    refusedWith(() => assetName('1.4.0', 'mips'), 'ABI');
    refusedWith(() => assetName('v1.4.0', 'universal'), 'without a "v"');
    refusedWith(() => assetName('1.4', 'universal'), 'version');
    refusedWith(() => assetName(`${PLACEHOLDER_PREFIX}1.4.0`, 'universal'), 'version');
  });
  it('never gives a placeholder file a real name', () => {
    const dir = temp();
    const files = apkNames(V).map((n, i) => ({ abi: ['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'][i], file: join(dir, `${PLACEHOLDER_PREFIX}${n}`) }));
    for (const f of files) writeFileSync(f.file, 'x');
    refusedWith(() => stageAssets({ apks: files, version: V, outDir: join(dir, 'out') }), 'PLACEHOLDER');
  });
  it('never stages a folder that carries the placeholder note', () => {
    const dir = folder();
    writeFileSync(join(dir, NOTE_NAME), 'no');
    const apks = ['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'].map((abi) => ({ abi, file: join(dir, assetName(V, abi)) }));
    refusedWith(() => stageAssets({ apks, version: V, outDir: join(temp(), 'out') }), NOTE_NAME);
  });
  it('stages four files under the real names and refuses a missing ABI', () => {
    const src = temp();
    const abis = ['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'];
    const apks = abis.map((abi) => ({ abi, file: join(src, `${abi}.signed`) }));
    for (const a of apks) writeFileSync(a.file, a.abi);
    const out = join(temp(), 'out');
    assert.deepEqual(stageAssets({ apks, version: V, outDir: out }).map((p) => p.slice(out.length + 1)), apkNames(V));
    refusedWith(() => stageAssets({ apks: apks.slice(1), version: V, outDir: out }), 'exactly one APK');
  });
});

describe('SHA256SUMS', () => {
  it('lists the four APKs and the IPA sorted, in the two-space format', () => {
    const dir = folder();
    const { text } = sums(dir);
    const lines = text.trimEnd().split('\n');
    assert.equal(lines.length, 5);
    assert.deepEqual(lines.map((l) => l.slice(66)), [...apkNames(V), ipaName(V)].sort());
    assert.ok(lines.every((l) => /^[0-9a-f]{64} {2}golpo-open-/.test(l)));
    assert.equal(readFileSync(join(dir, 'SHA256SUMS'), 'utf8'), text);
  });
  it('is read by the checksum tool of this machine', () => {
    const dir = folder();
    sums(dir);
    const tool = spawnSync('shasum', ['-a', '256', '-c', 'SHA256SUMS'], { cwd: dir, encoding: 'utf8' });
    const r = tool.error ? spawnSync('sha256sum', ['-c', 'SHA256SUMS'], { cwd: dir, encoding: 'utf8' }) : tool;
    assert.equal(r.status, 0, r.stdout + r.stderr);
    writeFileSync(join(dir, assetName(V, 'x86_64')), 'changed');
    const bad = tool.error ? spawnSync('sha256sum', ['-c', 'SHA256SUMS'], { cwd: dir, encoding: 'utf8' }) : spawnSync('shasum', ['-a', '256', '-c', 'SHA256SUMS'], { cwd: dir, encoding: 'utf8' });
    assert.notEqual(bad.status, 0);
  });
  it('passes the check when nothing changed, with signatures and extras that are allowed', () => {
    const dir = folder();
    writeFileSync(join(dir, 'golpo-open-1.4.0.ipa'), 'ipa');
    writeFileSync(join(dir, 'provenance.json'), '{}');
    sums(dir);
    writeFileSync(join(dir, 'SHA256SUMS.sig'), 'sig');
    writeFileSync(join(dir, 'provenance.json.sig'), 'sig');
    assert.deepEqual(checkChecksums({ dir, version: V }), []);
  });
  it('refuses to make one when an APK is missing', () => {
    const dir = folder();
    rmSync(join(dir, assetName(V, 'x86_64')));
    refusedWith(() => sums(dir), 'golpo-open-1.4.0-x86_64.apk: missing');
  });
  it('refuses to make one when the IPA is missing (it is a required asset since task 4.6)', () => {
    const dir = folder();
    rmSync(join(dir, ipaName(V)));
    refusedWith(() => sums(dir), 'golpo-open-1.4.0.ipa: missing');
  });
  it('refuses to make one for a placeholder build', () => {
    const dir = folder();
    writeFileSync(join(dir, `${PLACEHOLDER_PREFIX}golpo-open-${V}-universal.apk`), 'x');
    refusedWith(() => sums(dir), 'PLACEHOLDER');
    const other = folder();
    writeFileSync(join(other, NOTE_NAME), 'x');
    refusedWith(() => sums(other), NOTE_NAME);
  });
  it('refuses to make one for an unexpected file', () => {
    const dir = folder();
    writeFileSync(join(dir, 'notes.txt'), 'x');
    refusedWith(() => sums(dir), 'notes.txt: not a release asset');
  });
  it('refuses to make one unless the APK check says publishable, and that check needs the published fingerprint', () => {
    const dir = folder();
    refusedWith(() => generateChecksums({ dir, version: V, root: dir, check: fakeCheck(false) }), 'certificate is not the published one');
    // the real check, no fingerprint file and no Android tools: refuses, writes nothing
    refusedWith(() => generateChecksums({ dir, version: V, root: rootWith(undefined) }), 'publishable');
    assert.throws(() => readFileSync(join(dir, 'SHA256SUMS')));
  });
  it('the check refuses a missing SHA256SUMS', () => {
    assert.ok(checkChecksums({ dir: folder(), version: V }).some((p) => p.includes('SHA256SUMS: missing')));
  });
  it('the check refuses a missing file', () => {
    const dir = folder();
    sums(dir);
    rmSync(join(dir, assetName(V, 'arm64-v8a')));
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('arm64-v8a.apk: listed in SHA256SUMS but missing')));
  });
  it('the check refuses an asset that SHA256SUMS does not list', () => {
    const dir = folder();
    sums(dir);
    writeFileSync(join(dir, 'provenance.json'), '{}');
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('provenance.json: in') && p.includes('not listed')));
  });
  it('the check refuses an entry with no file (an extra line)', () => {
    const dir = folder();
    sums(dir);
    writeFileSync(join(dir, 'SHA256SUMS'), `${readFileSync(join(dir, 'SHA256SUMS'), 'utf8')}${MADE_UP}  provenance.json\n`);
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('provenance.json: listed in SHA256SUMS but missing')));
  });
  it('the check refuses a renamed file and says it looks renamed', () => {
    const dir = folder();
    sums(dir);
    renameSync(join(dir, assetName(V, 'x86_64')), join(dir, 'golpo-open-1.4.0-x86.apk'));
    const problems = checkChecksums({ dir, version: V });
    assert.ok(problems.some((p) => p.includes('x86_64.apk: listed in SHA256SUMS but missing') && p.includes('renamed')));
    assert.ok(problems.some((p) => p.includes('golpo-open-1.4.0-x86.apk')));
  });
  it('the check refuses a changed file', () => {
    const dir = folder();
    sums(dir);
    writeFileSync(join(dir, assetName(V, 'universal')), 'tampered');
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('universal.apk: changed')));
  });
  it('the check refuses a SHA256SUMS that leaves an APK out, a malformed line and a placeholder', () => {
    const dir = folder();
    sums(dir);
    const kept = readFileSync(join(dir, 'SHA256SUMS'), 'utf8').split('\n').filter((l) => !l.includes('armeabi')).join('\n');
    writeFileSync(join(dir, 'SHA256SUMS'), kept);
    const problems = checkChecksums({ dir, version: V });
    assert.ok(problems.some((p) => p.includes('armeabi-v7a.apk: not listed')));
    writeFileSync(join(dir, 'SHA256SUMS'), readFileSync(join(dir, 'SHA256SUMS'), 'utf8').split('\n').filter((l) => !l.includes('.ipa')).join('\n'));
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('golpo-open-1.4.0.ipa: not listed') && p.includes('the IPA')));
    writeFileSync(join(dir, 'SHA256SUMS'), 'not a checksum line\n');
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('line 1')));
    writeFileSync(join(dir, `${PLACEHOLDER_PREFIX}x.apk`), 'x');
    writeFileSync(join(dir, 'SHA256SUMS'), `${MADE_UP}  ${PLACEHOLDER_PREFIX}x.apk\n`);
    assert.ok(checkChecksums({ dir, version: V }).some((p) => p.includes('PLACEHOLDER')));
  });
});

describe('release notes', () => {
  it('say what changed, how to verify and show the fingerprint from the file', () => {
    const root = rootWith(`# made up for a test\n${MADE_UP}\n`);
    const text = releaseNotes({ version: V, changes: ['Playback no longer stops when the screen turns off.', '- The library opens faster.'], root });
    assert.ok(text.includes('- Playback no longer stops'));
    assert.ok(text.includes('- The library opens faster.'));
    assert.ok(text.includes(MADE_UP.match(/../g).join(':').toUpperCase()));
    assert.ok(text.includes('shasum -a 256 -c') && text.includes('sha256sum -c') && text.includes('SHA256SUMS'));
    assert.ok(text.includes(GUIDE_URL));
    assert.ok(!/\b[A-Z]{2,5}-\d{2,5}\b/.test(text.replace(/SHA-256|x86_64|arm64-v8a|armeabi-v7a/g, '')));
  });
  it('say "Maintenance release" and still show the fingerprint when nothing changed', () => {
    const root = rootWith(MADE_UP);
    const text = releaseNotes({ version: V, changes: ['', '  '], root });
    assert.ok(text.includes('Maintenance release'));
    assert.ok(text.includes('AB:AB:AB'));
  });
  it('mark a release candidate as a test version', () => {
    assert.ok(releaseNotes({ version: '1.5.0-rc.1', root: rootWith(MADE_UP) }).includes('pre-release'));
  });
  it('refuse without a fingerprint file, with an empty one and with a malformed one, printing nothing invented', () => {
    refusedWith(() => releaseNotes({ version: V, root: rootWith(undefined) }), 'missing');
    refusedWith(() => releaseNotes({ version: V, root: rootWith('# nothing yet\n') }), 'empty');
    refusedWith(() => releaseNotes({ version: V, root: rootWith('12:34\n') }), 'does not hold a SHA-256');
  });
  it('refuse a change line with a ticket number or only a commit hash', () => {
    const root = rootWith(MADE_UP);
    refusedWith(() => releaseNotes({ version: V, changes: ['Fixed it (OPN-206)'], root }), 'no ticket numbers');
    refusedWith(() => releaseNotes({ version: V, changes: ['5707e9ea6'], root }), 'commit hash');
  });
});

describe('command line', () => {
  const run = (...args) => spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
  it('prints notes, refuses without a fingerprint and checks a folder', () => {
    const root = rootWith(MADE_UP);
    const r = run('notes', '--version', V, '--root', root);
    assert.equal(r.status, 0, r.stderr);
    assert.ok(r.stdout.includes('Maintenance release'));
    const none = run('notes', '--version', V, '--root', rootWith(undefined));
    assert.equal(none.status, 1);
    assert.ok(none.stderr.includes('FAIL'));
    const dir = folder();
    sums(dir);
    assert.equal(run('check', '--dir', dir, '--version', V).status, 0);
    writeFileSync(join(dir, assetName(V, 'universal')), 'tampered');
    const bad = run('check', '--dir', dir, '--version', V);
    assert.equal(bad.status, 1);
    assert.ok(bad.stdout.includes('universal.apk: changed'));
  });
  it('exits 2 on a bad command', () => {
    assert.equal(run('nonsense').status, 2);
    assert.equal(main(['sums', '--dir', 'x']), 2);
  });
});
