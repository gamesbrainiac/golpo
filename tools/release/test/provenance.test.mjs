// Task 4.4: provenance.json, its signature and the one of SHA256SUMS (`npm test -- provenance`). Throwaway keys and random
// passphrases, made at run time in a temp folder; the published key is the one of a throwaway repository.
import assert from 'node:assert/strict';
import { createPrivateKey, generateKeyPairSync } from 'node:crypto';
import { appendFileSync, chmodSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, statSync, symlinkSync, writeFileSync } from 'node:fs';
import { homedir, hostname, userInfo } from 'node:os';
import { join } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { after, afterEach, describe, it } from 'node:test';
import { apkNames, releaseNotes } from '../assets.mjs';
import { PIN_FILES, ProvenanceError, TOOLCHAIN, parseIdentity, parseProvenance } from '../provenance.mjs';
import { encryptKey } from '../release-key.mjs';
import { PUBLIC_KEY_FILE, PUBLIC_KEY_NAME, SIGNED_FILES, keyFingerprint, namespaceOf, parsePublicKey, publicKeyLine, rawPublicKey, readPublishedKey, verifyCommand } from '../release-signature.mjs';
import { REAL_ROOT } from './android-open-fixture.mjs';
import { RUN, TAG, VERSION, createReadyFixture, createReleaseFixture, makeKey } from './provenance-fixture.mjs';
import { git, leaksIn, randomPassword } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const fixtures = [];
const keep = (f) => (fixtures.push(f), f);
after(() => fixtures.forEach((f) => f.cleanup()));

const SIGNATURES = ['SHA256SUMS.sig', 'provenance.json.sig'];
const read = (f, name) => readFileSync(join(f.release, name), 'utf8');
const signaturesIn = (f) => readdirSync(f.release).filter((n) => n.endsWith('.sig')).sort();
/** Runs `body` while a file of the fixture is changed, then puts the file back. */
const withFile = (file, change, body) => {
  const bytes = existsSync(file) ? readFileSync(file) : null;
  try {
    change(file);
    body();
  } finally {
    if (bytes) writeFileSync(file, bytes);
    else rmSync(file, { force: true });
  }
};
const assertNoLeak = (f, out, { keys = [f.key], extra = [] } = {}) => {
  const needles = [...keys.flatMap((k) => k.needles), ...extra.map((p) => ['typed passphrase', Buffer.from(p)])];
  for (const [what, needle] of needles) assert.ok(!Buffer.from(out).includes(needle), `${what} in the output`);
  assert.deepEqual(leaksIn(f.base, needles), []);
  assert.deepEqual(readdirSync(f.tmp), [], 'nothing in the temporary folder');
};

describe('the build identity (the input of task 4.6)', () => {
  const good = () => ({
    format: 1, tag: TAG, commit: 'a'.repeat(40), run: RUN,
    toolchain: Object.fromEntries(Object.keys(TOOLCHAIN).map((k) => [k, '1.2.3'])),
    pinFiles: Object.fromEntries(PIN_FILES.map((k) => [k, 'b'.repeat(64)])),
  });
  const refused = (change, pattern) => {
    const value = good();
    change(value);
    assert.throws(() => parseIdentity(JSON.stringify(value)), (e) => e instanceof ProvenanceError && pattern.test(e.message), String(pattern));
  };
  it('is accepted as documented', () => assert.deepEqual(parseIdentity(JSON.stringify(good())), good()));
  it('is refused when anything is missing, malformed or extra', () => {
    refused((v) => (v.format = 2), /format: not 1/);
    refused((v) => (v.tag = '1.4.0'), /tag: not a release tag/);
    refused((v) => (v.commit = 'a'.repeat(39)), /commit: not 40/);
    refused((v) => (v.run = 'run by me'), /run: not/);
    refused((v) => delete v.toolchain.dart, /toolchain: dart is missing/);
    refused((v) => (v.toolchain.xcode = 26), /the value of xcode is malformed/);
    refused((v) => (v.pinFiles['pubspec.lock'] = 'x'), /the value of pubspec\.lock is malformed/);
    refused((v) => delete v.pinFiles, /pinFiles: missing/);
    for (const text of ['', '[]', 'null', '{']) assert.throws(() => parseIdentity(text), /not a JSON object/);
  });
  it('has no room for a user, a host or a path, and does not repeat them', () => {
    for (const change of [
      (v) => (v.host = 'someones-mac.local'), (v) => (v.toolchain.host = 'someones-mac.local'), (v) => (v.pinFiles['/Users/someone/x'] = 'b'.repeat(64)),
      (v) => (v.toolchain.jdk = '17 /Users/someone/jdk'), (v) => (v.run = `${RUN} someone@example.invalid`),
    ]) {
      const value = good();
      change(value);
      assert.throws(() => parseIdentity(JSON.stringify(value)), (e) => e instanceof ProvenanceError && !/someone/.test(e.message));
    }
  });
});

describe('writing the provenance', TIMEOUT, () => {
  const f = keep(createReleaseFixture());
  const refused = (pattern, tag) => {
    const r = f.write(tag);
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, pattern);
    assert.ok(!existsSync(join(f.release, 'provenance.json')));
  };
  it('refuses a missing, foreign or disagreeing identity', () => {
    withFile(f.identityFile, (p) => rmSync(p), () => refused(/BUILD-IDENTITY\.json does not exist: the build step writes it/));
    const changed = (change, pattern) => withFile(f.identityFile, () => {
      const v = f.identity();
      change(v);
      f.writeIdentity(v);
    }, () => refused(pattern));
    changed((v) => (v.tag = 'v0.0.2'), /is of v0\.0\.2, not of v0\.0\.1-rc\.1/);
    changed((v) => (v.commit = 'a'.repeat(40)), /the tag v0\.0\.1-rc\.1 is commit [0-9a-f]{40}, the build was made from a{40}/);
    changed((v) => (v.pinFiles['.fvmrc'] = 'b'.repeat(64)), /\.fvmrc: its hash is not the one of commit/);
    changed((v) => (v.toolchain.flutter = '3.0.0'), /flutter was 3\.0\.0, the pin is/);
    changed((v) => (v.toolchain.jdk = '170.1'), /jdk was 170\.1, the pin is 17/);
    git(f, 'tag', '-d', TAG);
    refused(/the repository has no tag/);
    git(f, 'tag', TAG);
  });
  it('refuses a folder that is not the one of a release', () => {
    withFile(join(f.release, 'notes.txt'), (p) => writeFileSync(p, 'x'), () => refused(/notes\.txt: not a release asset/));
    withFile(join(f.release, 'SHA256SUMS'), (p) => writeFileSync(p, 'x'), () => refused(/the provenance comes before SHA256SUMS/));
    withFile(join(f.release, apkNames(VERSION)[0]), (p) => rmSync(p), () => refused(/universal\.apk: missing/));
    withFile(join(f.release, `golpo-open-${VERSION}.ipa`), (p) => rmSync(p), () => refused(/\.ipa: missing/));
    refused(/not a release tag/, '0.0.1');
  });
  it('refuses without a published key', () => {
    withFile(join(f.root, PUBLIC_KEY_FILE), (p) => rmSync(p), () => refused(/golpo-release\.pub does not exist: publish the public half/));
  });
  it('names commit, tag, run, builder and every asset, the same bytes every time, and nothing about this machine', () => {
    assert.equal(f.write().code, 0);
    const text = read(f, 'provenance.json');
    const p = JSON.parse(text);
    const { toolchain, pinFiles, commit } = f.identity();
    assert.deepEqual({ ...p, assets: null }, { format: 1, tag: TAG, commit, run: RUN, builder: { toolchain, pinFiles }, assets: null });
    assert.deepEqual(Object.keys(p.assets), [...apkNames(VERSION), `golpo-open-${VERSION}.ipa`, PUBLIC_KEY_NAME].sort());
    for (const [name, hash] of Object.entries(p.assets)) assert.equal(spawnSync('shasum', ['-a', '256', join(f.release, name)], { encoding: 'utf8' }).stdout.slice(0, 64), hash);
    assert.equal(read(f, PUBLIC_KEY_NAME), publicKeyLine(f.key.raw));
    f.writeIdentity(`${JSON.stringify(Object.fromEntries(Object.entries(f.identity()).reverse()), null, 7)}\n`);
    assert.equal(f.write().code, 0);
    assert.equal(read(f, 'provenance.json'), text);
    for (const personal of [userInfo().username, hostname(), homedir(), f.base]) assert.ok(!text.includes(personal));
    assert.doesNotMatch(text, /@|\/Users\/|\/home\//);
  });
  it('is read strictly: another order, an extra or a doubled key is refused', () => {
    const text = read(f, 'provenance.json');
    parseProvenance(text);
    for (const bad of [text.trimEnd(), text.replace('"format": 1,', '"format": 1,\n  "format": 1,'), text.replace('"format": 1,', '"format": 1,\n  "host": "x",'), JSON.stringify(JSON.parse(text)), text.replace(/ {4}"golpo-open-[^"]*x86_64.*\n/, '')]) {
      assert.notEqual(bad, text);
      assert.throws(() => parseProvenance(bad), ProvenanceError);
    }
  });
});

describe('sign and verify', TIMEOUT, () => {
  const f = keep(createReadyFixture());
  const r = f.sign();
  /** A copy of the signed folder, changed; the verify command must fail with the pattern. */
  const altered = (change, pattern, options = {}) => {
    const dir = join(f.base, 'copy');
    cpSync(f.release, dir, { recursive: true });
    try {
      change(dir);
      const v = f.verify({ dir, ...options });
      assert.equal(v.code, 1, v.out);
      assert.match(v.out, pattern);
      assert.doesNotMatch(v.out, /genuine/);
    } finally {
      rmSync(dir, { recursive: true });
    }
  };
  it('writes the two signatures and says what it signed', () => {
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(signaturesIn(f), SIGNATURES);
    assert.match(r.out, new RegExp(`${TAG}, commit ${git(f, 'rev-parse', 'HEAD')}, run ${RUN}`));
    assert.equal(r.out.match(/^ {2}[0-9a-f]{64} {2}\S+$/gm).length, 6);
    assert.ok(r.out.includes(`PASS: signed with ${keyFingerprint(f.key.raw)}, the published key`));
  });
  it('verifies against the published key', () => {
    const v = f.verify();
    assert.equal(v.code, 0, v.out);
    assert.match(v.out, /is genuine/);
    assert.equal(f.verify({ extra: ['--public-key', join(f.root, PUBLIC_KEY_FILE)] }).code, 0);
  });
  it('is not signed twice', () => {
    const before = read(f, SIGNATURES[0]);
    const again = f.sign();
    assert.equal(again.code, 1);
    assert.match(again.out, /signatures are never overwritten/);
    assert.equal(read(f, SIGNATURES[0]), before);
  });
  it('leaves no key and no passphrase in output, arguments, environments and files', () => {
    assert.match(readFileSync(f.toolLog, 'utf8'), /git -C .*cat-file/, 'the log of the started programs is not empty');
    assertNoLeak(f, r.out);
  });
  it('the scan of this test finds a planted passphrase and key (it is not blind)', () => {
    for (const [what, needle] of f.key.needles) {
      withFile(join(f.base, 'planted'), (p) => writeFileSync(p, needle), () => assert.throws(() => assertNoLeak(f, r.out), new RegExp(`${what.replace(/[()]/g, '.')} in .*planted`)));
    }
    assert.throws(() => assertNoLeak(f, `x${f.key.passphrase}x`), /in the output/);
  });
  it('fails for an altered file, SHA256SUMS, provenance, signature or key copy', () => {
    altered((d) => appendFileSync(join(d, apkNames(VERSION)[1]), 'x'), /arm64-v8a\.apk: changed/);
    altered((d) => appendFileSync(join(d, 'SHA256SUMS'), `${'0'.repeat(64)}  golpo-open-${VERSION}.ipa\n`), /SHA256SUMS: changed after it was signed/);
    altered((d) => writeFileSync(join(d, 'provenance.json'), read(f, 'provenance.json').replace(RUN, '20270115T093001Z-1a2b3c4d')), /provenance\.json: changed after it was signed/);
    altered((d) => writeFileSync(join(d, 'SHA256SUMS.sig'), read(f, 'SHA256SUMS.sig').replace(/.\n-----END/, (m) => `${m[0] === 'A' ? 'B' : 'A'}\n-----END`)), /SHA256SUMS\.sig: not a signature|does not match/);
    altered((d) => writeFileSync(join(d, 'SHA256SUMS.sig'), 'nonsense'), /not a signature of this format/);
    altered((d) => rmSync(join(d, 'provenance.json.sig')), /provenance\.json\.sig is missing/);
  });
  it('fails when the signatures are swapped between the two files', () => {
    altered((d) => {
      renameSync(join(d, SIGNATURES[0]), join(d, 'x'));
      renameSync(join(d, SIGNATURES[1]), join(d, SIGNATURES[0]));
      renameSync(join(d, 'x'), join(d, SIGNATURES[1]));
    }, /SHA256SUMS\.sig: a signature for "golpo-open\/v0\.0\.1-rc\.1\/provenance\.json", not for "golpo-open\/v0\.0\.1-rc\.1\/SHA256SUMS"/);
  });
  it('fails for another version than the one that was signed', () => {
    altered(() => {}, /a signature for "golpo-open\/v0\.0\.1-rc\.1\/SHA256SUMS", not for "golpo-open\/v0\.0\.2\/SHA256SUMS"/, { tag: 'v0.0.2' });
  });
  it('fails against another key', () => {
    const other = makeKey(f, { name: 'other.key' });
    const file = join(f.base, 'other.pub');
    writeFileSync(file, publicKeyLine(other.raw));
    altered(() => {}, /made with another key \(SHA256:.*not the published one/, { extra: ['--public-key', file] });
  });
  it('refuses clearly while the published key does not exist', () => {
    withFile(join(f.root, PUBLIC_KEY_FILE), (p) => rmSync(p), () => altered(() => {}, /golpo-release\.pub does not exist: publish the public half/));
  });
});

const sshKeygen = spawnSync('ssh-keygen', ['-Y', 'verify'], { encoding: 'utf8' });
describe('the instructions for a stranger, with the ssh-keygen of this machine', { ...TIMEOUT, skip: (sshKeygen.error || /unknown option/.test(sshKeygen.stderr)) && 'needs ssh-keygen of OpenSSH 8.1 or newer' }, () => {
  const f = keep(createReadyFixture());
  f.sign();
  const typed = (command) => {
    const r = spawnSync('sh', ['-c', command], { cwd: f.release, encoding: 'utf8' });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  it('the command of the release notes and of docs/releasing.md says Good for both files', () => {
    for (const file of SIGNED_FILES) {
      const r = typed(verifyCommand(TAG, file));
      assert.equal(r.code, 0, r.out);
      assert.ok(r.out.startsWith(`Good "${namespaceOf(TAG, file)}" signature for golpo-release with ED25519 key ${keyFingerprint(f.key.raw)}`), r.out);
    }
    const notes = releaseNotes({ version: VERSION, root: f.root });
    assert.ok(notes.includes(verifyCommand(TAG, 'SHA256SUMS')));
    const docs = readFileSync(join(REAL_ROOT, 'docs/releasing.md'), 'utf8');
    for (const file of SIGNED_FILES) assert.ok(docs.includes(verifyCommand('v1.4.0', file)), file);
  });
  it('it fails for a changed file, a swapped signature and another version', () => {
    withFile(join(f.release, 'SHA256SUMS'), (p) => appendFileSync(p, 'x'), () => assert.notEqual(typed(verifyCommand(TAG, 'SHA256SUMS')).code, 0));
    assert.notEqual(typed(verifyCommand(TAG, 'SHA256SUMS').replace('SHA256SUMS.sig', 'provenance.json.sig')).code, 0);
    assert.notEqual(typed(verifyCommand('v0.0.1', 'SHA256SUMS')).code, 0);
  });
});

describe('refusals before the passphrase is read', TIMEOUT, () => {
  const f = keep(createReadyFixture());
  afterEach(() => assert.deepEqual(signaturesIn(f), []));
  // the passphrase given here is wrong on purpose: a refusal that comes too late would say so
  const refused = (options, pattern, code = 1) => {
    const r = f.sign({ passphrase: 'not the passphrase', ...options });
    assert.equal(r.code, code, r.out);
    assert.match(r.out, pattern);
    assert.doesNotMatch(r.out, /passphrase is wrong/);
    return r;
  };
  it('a published key that is missing, empty, malformed, marked TEST ONLY or not committed', () => {
    const file = join(f.root, PUBLIC_KEY_FILE);
    withFile(file, (p) => rmSync(p), () => refused({}, /tools\/release\/golpo-release\.pub does not exist: publish the public half/));
    withFile(file, (p) => writeFileSync(p, '# later\n'), () => refused({}, /golpo-release\.pub is empty/));
    withFile(file, (p) => writeFileSync(p, 'golpo-release ssh-ed25519 AAAA\n'), () => refused({}, /does not hold exactly one line/));
    withFile(file, (p) => appendFileSync(p, '# TEST ONLY\n'), () => refused({}, /golpo-release\.pub is marked TEST ONLY/));
    git(f, 'rm', '-q', '--cached', PUBLIC_KEY_FILE);
    refused({}, /golpo-release\.pub is not committed/);
    git(f, 'reset', '-q');
  });
  it('a key file that is missing, readable by others, in a repository, marked TEST ONLY, not encrypted or of another format', () => {
    refused({ key: { file: join(f.base, 'keys/none.key') } }, /is not a file/);
    refused({ key: makeKey(f, { name: 'open.key', mode: 0o644 }) }, /can be read by others \(mode 644\)/);
    refused({ key: makeKey(f, { name: 'inside.key', dir: join(f.root, 'build') }) }, /inside a git working tree/);
    refused({ key: makeKey(f, { name: 'test-only.key' }) }, /the key file is marked TEST ONLY/);
    refused({ key: makeKey(f, { name: 'marked.key', before: 'Golpo TEST ONLY key\n' }) }, /the key file is marked TEST ONLY/);
    refused({ key: makeKey(f, { name: 'plain.key', encrypted: false }) }, /the key file is NOT ENCRYPTED/);
    const file = join(f.base, 'keys/text.key');
    writeFileSync(file, 'nothing', { mode: 0o600 });
    refused({ key: { file } }, /does not hold exactly one PEM key/);
    writeFileSync(file, '-----BEGIN OPENSSH PRIVATE KEY-----\n');
    refused({ key: { file } }, /is not an encrypted PKCS#8 file/);
  });
  it('a release folder that does not agree with itself', () => {
    const at = (name) => join(f.release, name);
    withFile(at(apkNames(VERSION)[0]), (p) => appendFileSync(p, 'x'), () => refused({}, /universal\.apk: changed/));
    withFile(at('SHA256SUMS'), (p) => rmSync(p), () => refused({}, /SHA256SUMS is missing/));
    withFile(at('provenance.json'), (p) => rmSync(p), () => refused({}, /provenance\.json is missing/));
    // a provenance of other bytes, with a SHA256SUMS that agrees with it
    withFile(at('SHA256SUMS'), () => withFile(at('provenance.json'), (p) => {
      writeFileSync(p, readFileSync(p, 'utf8').replace(/("golpo-release\.pub": ")[0-9a-f]{8}/, '$100000000'));
      rmSync(at('SHA256SUMS'));
      assert.equal(f.sums().code, 0);
    }, () => refused({}, /golpo-release\.pub: provenance\.json and SHA256SUMS do not say the same/)), () => {});
  });
  it('another commit, uncommitted changes, a moved tag', () => {
    withFile(join(f.root, 'pubspec.lock'), (p) => appendFileSync(p, '# changed\n'), () => refused({}, /uncommitted changes: pubspec\.lock/));
    git(f, 'commit', '-q', '--allow-empty', '-m', 'later');
    refused({}, /the source is at commit [0-9a-f]{40}, the release was built from/);
    git(f, 'tag', '-f', TAG);
    git(f, 'reset', '-q', '--hard', 'HEAD~1');
    refused({}, /the tag v0\.0\.1-rc\.1 is commit/);
    git(f, 'tag', '-f', TAG);
  });
  it('APKs that are not signed with the release certificate', () => {
    withFile(join(f.root, 'tools/release/signing-fingerprint.txt'), (p) => {
      writeFileSync(p, `${'cd'.repeat(32)}\n`);
      git(f, 'update-index', '--assume-unchanged', 'tools/release/signing-fingerprint.txt');
    }, () => refused({}, /the APKs do not pass the release check:[^]*not the published/));
    git(f, 'update-index', '--no-assume-unchanged', 'tools/release/signing-fingerprint.txt');
  });
  it('a passphrase as an argument (not repeated), a bad tag, a missing option, no terminal', () => {
    const typed = randomPassword();
    const r = refused({ extra: [`--passphrase=${typed}`] }, /a passphrase is never an argument/, 2);
    assert.ok(!r.out.includes(typed));
    refused({ tag: '0.0.1' }, /must start with "v"/, 2);
    refused({ args: [f.script, TAG, '--key', f.key.file] }, /usage: sign-release\.sh/, 2);
    refused({ args: f.signArgs() }, /no terminal to ask for the passphrase on/, 2);
  });
});

describe('refusals of the key itself', TIMEOUT, () => {
  const f = keep(createReadyFixture());
  const refused = (options, pattern, leak) => {
    const r = f.sign(options);
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, pattern);
    assert.deepEqual(signaturesIn(f), []);
    assertNoLeak(f, r.out, leak);
  };
  it('a wrong and an empty passphrase', () => {
    const typed = randomPassword();
    refused({ passphrase: typed }, /the passphrase is wrong/, { extra: [typed] });
    refused({ passphrase: '' }, /no passphrase was given/);
  });
  it('another key than the published one, naming both', () => {
    const key = makeKey(f, { name: 'other.key' });
    refused({ key }, new RegExp(`the key is ${keyFingerprint(key.raw).replace(/[+/]/g, '.')}, the published one .*: this is not the release signing key`), { keys: [f.key, key] });
  });
  it('a key of another kind', () => {
    const key = makeKey(f, { name: 'x.key', type: 'ed448' });
    refused({ key }, /the key is not an ed25519 key/);
  });
});

describe('stopped by a signal', TIMEOUT, () => {
  const f = keep(createReadyFixture());
  const before = readdirSync(f.release).sort();
  for (const [signal, code] of [['SIGINT', 130], ['SIGTERM', 143], ['SIGHUP', 129]]) {
    it(`${signal} while it waits for the passphrase`, async () => {
      const { child, ready, done } = f.startSign();
      await ready;
      child.kill(signal);
      const r = await done;
      assert.equal(r.code, code, r.out);
      assert.match(r.out, new RegExp(`stopped \\(${signal}\\); no signature was left`));
      assert.deepEqual(readdirSync(f.release).sort(), before);
      assertNoLeak(f, r.out);
    });
  }
  it('at any moment after the passphrase: either both signatures and success, or none', async () => {
    for (const delay of [0, 1, 2, 4, 8, 16, 32]) {
      const { child, ready, done } = f.startSign();
      await ready;
      child.stdin.end(`${f.key.passphrase}\n`);
      await new Promise((r) => setTimeout(r, delay));
      child.kill('SIGTERM');
      const r = await done;
      // (null: the process had finished its work and was ending when the signal came)
      if (r.out.includes('PASS')) assert.deepEqual(signaturesIn(f), SIGNATURES, r.out);
      else {
        assert.equal(r.code, 143, r.out);
        assert.deepEqual(signaturesIn(f), []);
      }
      assertNoLeak(f, r.out);
      f.removeSignatures();
    }
  });
});

describe('on a terminal', { ...TIMEOUT, skip: !existsSync('/usr/bin/expect') && 'needs /usr/bin/expect (part of macOS)' }, () => {
  const f = keep(createReadyFixture());
  /** Types `answers` one after the other, each when the prompt appears: { code, out } with all the terminal showed. */
  const typed = (answers, args = f.signArgs()) => {
    const program = `set answers $env(ANSWERS)
unset env(ANSWERS)
set timeout 60
spawn -noecho bash ${args.join(' ')}
foreach a $answers { expect "Passphrase of"; expect "): "; send -- [subst -nocommands -novariables $a] }
expect eof
exit [lindex [wait] 3]
`;
    const r = spawnSync('/usr/bin/expect', ['-c', program], { cwd: f.base, encoding: 'utf8', env: { ...f.env, ANSWERS: answers.map((a) => `{${a}}`).join(' ') } });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  it('ctrl-C stops it, three wrong passphrases end it, nothing is signed', () => {
    const stopped = typed(['abc\\003']);
    assert.equal(stopped.code, 130, stopped.out);
    assert.match(stopped.out, /stopped at the passphrase; nothing was signed/);
    const wrong = randomPassword();
    const r = typed([`${wrong}\\r`, `${wrong}\\r`, `${wrong}\\r`]);
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /the passphrase is wrong/);
    assertNoLeak(f, r.out, { extra: [wrong] });
    assert.deepEqual(signaturesIn(f), []);
  });
  it('public-key prints the line to publish and signs nothing', () => {
    const r = typed([`${f.key.passphrase}\\r`], [f.script, 'public-key', '--key', f.key.file]);
    assert.equal(r.code, 0, r.out);
    assert.ok(r.out.replaceAll('\r', '').includes(`\n${publicKeyLine(f.key.raw)}`), r.out);
    assert.deepEqual(signaturesIn(f), []);
    assertNoLeak(f, r.out);
  });
  it('signs after a typing mistake and shows nothing of what is typed', () => {
    const r = typed(['mistake\\r', `${f.key.passphrase}\\r`]);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /the passphrase is wrong, once more/);
    assert.doesNotMatch(r.out, /mistake/);
    assertNoLeak(f, r.out);
    assert.equal(f.verify().code, 0);
  });
});

describe('new-key', TIMEOUT, () => {
  const f = keep(createReleaseFixture());
  const keys = join(f.base, 'made');
  mkdirSync(keys, { mode: 0o700 });
  const args = (file, { name = 'Golpo Open', extra = ['--passphrase-stdin'] } = {}) => [f.script, 'new-key', '--key', file, '--name', name, ...extra];
  const run = (file, lines, options) => {
    const r = spawnSync('bash', args(file, options), { cwd: f.base, encoding: 'utf8', input: lines.map((l) => `${l}\n`).join(''), env: f.env });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  /** The key in the file as makeKey gives it, needles included. */
  const opened = (file, passphrase) => {
    const key = createPrivateKey({ key: readFileSync(file), passphrase });
    const seed = Buffer.from(key.export({ format: 'jwk' }).d, 'base64url');
    return { file, passphrase, raw: rawPublicKey(key), needles: [
      ['passphrase', Buffer.from(passphrase)], ['private key (bytes)', seed], ['private key (hex)', Buffer.from(seed.toString('hex'))],
      ['private key (base64)', Buffer.from(seed.toString('base64').slice(0, 40))], ['private key (PEM line)', Buffer.from(key.export({ type: 'pkcs8', format: 'pem' }).split('\n')[1])],
    ] };
  };
  const refused = (file, lines, pattern, { code = 1, ...options } = {}) => {
    const before = readdirSync(keys);
    const r = run(file, lines, options);
    assert.equal(r.code, code, r.out);
    assert.match(r.out, pattern);
    assert.deepEqual(readdirSync(keys), before, 'no file is left');
    for (const l of lines) assert.ok(!r.out.includes(l), 'what was typed is not repeated');
  };
  const passphrase = randomPassword();

  it('makes a file that only its owner reads, that public-key opens, and shows nothing but the public half', () => {
    const file = join(keys, 'a.key');
    const r = run(file, [passphrase, passphrase]);
    assert.equal(r.code, 0, r.out);
    assert.equal(statSync(file).mode & 0o777, 0o600);
    const key = opened(file, passphrase);
    assert.ok(r.out.includes(keyFingerprint(key.raw)));
    assertNoLeak(f, r.out, { keys: [key] });
    const line = spawnSync('bash', [f.script, 'public-key', '--key', file, '--passphrase-stdin'], { cwd: f.base, encoding: 'utf8', input: `${passphrase}\n`, env: f.env });
    assert.equal(line.stdout, publicKeyLine(key.raw), 'standard output is the line alone');
    assert.deepEqual(parsePublicKey(line.stdout).raw, key.raw);
  });
  it('derives the key of the file with scrypt, and every file is another one', () => {
    const { privateKey } = generateKeyPairSync('ed25519');
    const [one, two] = [encryptKey(privateKey, Buffer.from(passphrase)), encryptKey(privateKey, Buffer.from(passphrase))];
    assert.notEqual(one, two);
    const bytes = Buffer.from(one.split('\n').slice(1, -2).join(''), 'base64');
    assert.ok(bytes.includes(Buffer.from('06092b06010401da47040b', 'hex')), 'scrypt');
    assert.ok(bytes.includes(Buffer.from('02024000020108020110', 'hex')), 'N 16384, r 8, p 16');
    assert.ok(bytes.includes(Buffer.from('060960864801650304012a', 'hex')), 'AES-256-CBC');
    for (const wrong of ['', `${passphrase}x`]) assert.throws(() => createPrivateKey({ key: one, passphrase: wrong }));
  });
  it('is a standard file: OpenSSL 3 opens it', { skip: !/^OpenSSL [3-9]/.test(spawnSync('openssl', ['version'], { encoding: 'utf8' }).stdout ?? '') && 'needs OpenSSL 3 or newer; the openssl of macOS has no ed25519' }, () => {
    const file = join(keys, 'a.key');
    const r = spawnSync('openssl', ['pkey', '-in', file, '-passin', 'env:P', '-pubout', '-outform', 'DER'], { stdio: ['ignore', 'pipe', 'pipe'], env: { ...process.env, P: passphrase } });
    assert.equal(r.status, 0, r.stderr.toString());
    assert.deepEqual(r.stdout.subarray(-32), opened(file, passphrase).raw);
  });
  it('refuses an existing file, a dangling link, a folder that is missing, open to others or in a repository', () => {
    const file = join(keys, 'a.key');
    const before = readFileSync(file);
    refused(file, [passphrase, passphrase], /exists already: a key file is never overwritten/);
    assert.deepEqual(readFileSync(file), before);
    symlinkSync(join(f.base, 'elsewhere.key'), join(keys, 'link.key'));
    refused(join(keys, 'link.key'), [passphrase, passphrase], /exists already/);
    assert.ok(!existsSync(join(f.base, 'elsewhere.key')));
    refused(join(f.base, 'none/a.key'), [passphrase, passphrase], /the folder .* does not exist/);
    refused('/golpo-release.key', [passphrase, passphrase], /the folder \/ for the key file belongs to another user|is open to others/);
    const open = join(f.base, 'open');
    mkdirSync(open);
    chmodSync(open, 0o755);
    refused(join(open, 'a.key'), [passphrase, passphrase], /is open to others \(mode 755\): chmod 700 it/);
    const inside = join(f.root, 'build/keys');
    mkdirSync(inside, { recursive: true, mode: 0o700 });
    refused(join(inside, 'a.key'), [passphrase, passphrase], /inside a git working tree/);
    symlinkSync(inside, join(f.base, 'way-in'));
    refused(join(f.base, 'way-in/a.key'), [passphrase, passphrase], /inside a git working tree/);
    assert.deepEqual([readdirSync(open), readdirSync(inside)], [[], []]);
  });
  it('refuses two different passphrases, a short one, one line only, an argument, a strange name and no terminal', () => {
    const file = join(keys, 'b.key');
    refused(file, [passphrase, randomPassword()], /the two passphrases are different; no key was made/);
    refused(file, ['fifteen-letters', 'fifteen-letters'], /shorter than 16 characters; no key was made/);
    refused(file, [passphrase], /no passphrase was given/);
    refused(file, [], /no passphrase was given/);
    refused(file, [], /a passphrase is never an argument/, { extra: ['--passphrase=abc'], code: 2 });
    refused(file, [], /no terminal to ask for the passphrase on/, { extra: [], code: 2 });
    refused(file, [], /the name is 1 to 60 letters/, { name: '-----BEGIN', code: 2 });
    refused(file, [], /--name needs a value/, { name: '', code: 2 });
  });
  it('marks a TEST ONLY key, whose public line never counts as published', () => {
    const file = join(keys, 'marked.key');
    assert.equal(run(file, [passphrase, passphrase], { name: 'TEST ONLY key' }).code, 0);
    const r = f.sign({ passphrase, args: [f.script, 'public-key', '--key', file, '--passphrase-stdin'] });
    assert.equal(r.code, 0, r.out);
    assert.match(parsePublicKey(r.out).problem, /TEST ONLY/);
  });
  it('stopped by a signal at any moment: either a whole key and success, or no file', async () => {
    const file = join(keys, 'signal.key');
    for (const delay of [0, 50, 200, 400, 700, 1000, 1300]) {
      const child = spawn('bash', args(file), { cwd: f.base, env: f.env });
      let out = '';
      await new Promise((ready) => {
        for (const s of [child.stdout, child.stderr]) s.on('data', (d) => (out += d, out.includes('New passphrase') && ready()));
        child.on('close', ready);
      });
      child.stdin.on('error', () => {});
      child.stdin.end(`${passphrase}\n${passphrase}\n`);
      const closed = new Promise((r) => child.on('close', r));
      await new Promise((r) => setTimeout(r, delay));
      child.kill('SIGTERM');
      const code = await closed;
      if (out.includes(': made ')) opened(file, passphrase);
      else {
        assert.equal(code, 143, out);
        assert.ok(!existsSync(file), out);
      }
      rmSync(file, { force: true });
    }
  });
  it('on a terminal: asks again after a difference, shows nothing of what is typed, and ctrl-C makes no key', { skip: !existsSync('/usr/bin/expect') && 'needs /usr/bin/expect (part of macOS)' }, () => {
    const typed = (answers, file) => {
      const program = `set answers $env(ANSWERS)
unset env(ANSWERS)
set timeout 60
spawn -noecho bash ${args(file, { name: 'Golpo', extra: [] }).join(' ')}
foreach a $answers { expect -re "(type\\\\)|again): "; send -- [subst -nocommands -novariables $a] }
expect eof
exit [lindex [wait] 3]
`;
      const r = spawnSync('/usr/bin/expect', ['-c', program], { cwd: f.base, encoding: 'utf8', env: { ...f.env, ANSWERS: answers.map((a) => `{${a}}`).join(' ') } });
      return { code: r.status, out: r.stdout + r.stderr };
    };
    const file = join(keys, 'typed.key');
    const stopped = typed([`${passphrase}\\r`, 'abc\\003'], file);
    assert.equal(stopped.code, 130, stopped.out);
    assert.match(stopped.out, /stopped at the passphrase; no key was made/);
    assert.ok(!existsSync(file));
    const r = typed([`${passphrase}\\r`, 'mistake\\r', `${passphrase}\\r`, `${passphrase}\\r`], file);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /the two passphrases are different, once more from the start/);
    assert.doesNotMatch(r.out, /mistake/);
    assertNoLeak(f, r.out, { keys: [opened(file, passphrase)] });
  });
});

describe('the published key of this repository', () => {
  it('is a real one, or refused clearly while the owner has not made it', () => {
    const { raw, problem } = readPublishedKey(REAL_ROOT);
    if (existsSync(join(REAL_ROOT, PUBLIC_KEY_FILE))) assert.equal(raw?.length, 32, problem);
    else assert.match(problem, /golpo-release\.pub does not exist: publish the public half/);
  });
});
