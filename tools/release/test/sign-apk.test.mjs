// Task 2.5: the signing step (`npm test -- sign-apk`). Throwaway keys and random passwords, made at run time in a temp
// folder; the fingerprint file is the one of a throwaway repository. No real key is made, asked for or imitated.
import assert from 'node:assert/strict';
import { appendFileSync, chmodSync, copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, afterEach, describe, it } from 'node:test';
import { FINGERPRINT_FILE } from '../android-open-check.mjs';
import { parseArgs, parseKeytool, sameContents } from '../sign-apk.mjs';
import { writeApk } from './android-open-fixture.mjs';
import { TAG, VERSION, createSignFixture, git, keyNeedles, leaksIn, makeKeystore, randomPassword, runSign, signArgs, startSign } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 60_000 };
const fixtures = [];
const fixture = (options) => {
  const f = createSignFixture(options);
  fixtures.push(f);
  return f;
};
after(() => fixtures.forEach((f) => f.cleanup()));

const colons = (hex) => hex.match(/../g).join(':').toUpperCase();
const NAMES = ['arm64-v8a', 'armeabi-v7a', 'universal', 'x86_64'].map((abi) => `golpo-open-${VERSION}-${abi}.apk`);
const releaseDir = (f) => join(f.root, 'build/release');

/** Nothing signed and no work folder is left. */
const assertNothingLeft = (f) => {
  assert.ok(!existsSync(f.signed), 'no signed folder');
  const parent = dirname(f.signed);
  assert.deepEqual(existsSync(parent) ? readdirSync(parent) : [], [], 'no work folder');
};
/** The password and the key are in no output, argument, environment or file. */
const assertNoLeak = (f, out, { keys = [f.key], extra = [] } = {}) => {
  const needles = [...keys.flatMap((k) => [['password', Buffer.from(k.password)], ...keyNeedles(k)]), ...extra.map((p) => ['typed password', Buffer.from(p)])];
  for (const [what, needle] of needles) assert.ok(!Buffer.from(out).includes(needle), `${what} in the output`);
  assert.deepEqual(leaksIn(f.base, needles), []);
};

describe('a good run', TIMEOUT, () => {
  const f = fixture();
  const r = runSign(f);
  it('leaves the four signed files under their release names and no work folder', () => {
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(readdirSync(f.signed).sort(), NAMES);
    assert.deepEqual(readdirSync(dirname(f.signed)), [VERSION], 'the work folder is gone');
  });
  it('says commit, fingerprint, sizes and hashes, and nothing else about the key', () => {
    assert.match(r.out, new RegExp(`source commit ${git(f, 'rev-parse', 'HEAD')}`));
    assert.ok(r.out.includes(`the published one, SHA-256 ${colons(f.key.sha256)}`));
    assert.equal(r.out.match(/bytes {2}SHA-256 [0-9a-f]{64}/g).length, 4);
    assert.match(r.out, /PASS: four signed files/);
    assert.doesNotMatch(r.out, /THROWAWAY|madeup|whoever/);
  });
  it('signs with v2 and v3 only, from private copies, and hands the password over on standard input', () => {
    const signs = f.calls().filter((c) => c.tool === 'apksigner' && c.args[0] === 'sign');
    assert.equal(signs.length, 4);
    for (const { args } of signs) {
      const text = args.join(' ');
      assert.match(text, /--ks-pass stdin --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled true --v4-signing-enabled false --debuggable-apk-permitted false/);
      assert.match(args.at(-1), /\/\.signing-\d+-[^/]+\/in\/PLACEHOLDER-/);
    }
  });
  it('gives the key tools a small environment without a password', () => {
    for (const c of f.calls().filter((x) => x.args.includes('-list') || x.args[0] === 'sign')) {
      assert.ok(!('GOLPO_MANIFEST_DUMP' in c.env), 'the caller\'s environment is not passed on');
      assert.match(c.env.TMPDIR, /\/\.signing-\d+-/);
    }
  });
  it('leaves no key and no password in output, arguments, environments and files', () => assertNoLeak(f, r.out));
  it('refuses to overwrite its result', () => {
    const again = runSign(f);
    assert.equal(again.code, 1);
    assert.match(again.out, /exists: signed files are never overwritten/);
    assert.deepEqual(readdirSync(f.signed).sort(), NAMES);
  });
  it('the scan of this test finds a planted password (it is not blind)', () => {
    const planted = join(f.base, 'planted.log');
    writeFileSync(planted, `x${f.key.password}x`);
    try {
      assert.throws(() => assertNoLeak(f, r.out), /password in .*planted\.log/s);
      assert.throws(() => assertNoLeak(f, f.key.password), /password in the output/);
    } finally {
      rmSync(planted);
    }
  });
});

describe('refusals before the password is read', TIMEOUT, () => {
  const f = fixture();
  const build = join(releaseDir(f), 'android-open');
  /** Refused, nothing left, and no tool ever got the keystore. */
  const refused = (options, pattern, code = 1) => {
    writeFileSync(f.toolLog, '');
    const r = runSign(f, options);
    assert.equal(r.code, code, r.out);
    assert.match(r.out, pattern);
    assert.ok(!f.calls().some((c) => c.args.includes('-keystore') || c.args.includes('--ks')), 'the keystore was not opened');
    assertNothingLeft(f);
    return r;
  };
  const withFile = (path, change, body) => {
    const bytes = readFileSync(path);
    try {
      change(path);
      body();
    } finally {
      writeFileSync(path, bytes);
    }
  };

  it('no published fingerprint, or an empty, malformed or uncommitted one', () => {
    const file = join(f.root, FINGERPRINT_FILE);
    withFile(file, (p) => rmSync(p), () => refused({}, /signing-fingerprint\.txt does not exist: publish/));
    withFile(file, (p) => writeFileSync(p, '# later\n'), () => refused({}, /is empty/));
    withFile(file, (p) => writeFileSync(p, 'abc\n'), () => refused({}, /does not hold a SHA-256 fingerprint/));
    git(f, 'rm', '-q', '--cached', FINGERPRINT_FILE);
    refused({}, /signing-fingerprint\.txt is not committed/);
    git(f, 'reset', '-q');
  });
  it('a source with uncommitted changes, and another commit than the build\'s', () => {
    const file = join(f.root, 'tools/versions.env');
    withFile(file, (p) => appendFileSync(p, '# changed\n'), () => refused({}, /uncommitted changes: tools\/versions\.env/));
    git(f, 'commit', '-q', '--allow-empty', '-m', 'later');
    refused({}, /the source is at commit [0-9a-f]{40}, the placeholder build was made from [0-9a-f]{40}/);
    git(f, 'reset', '-q', '--hard', 'HEAD~1');
  });
  it('a build whose record is missing, dirty, or of another version', () => {
    const record = join(build, 'BUILD-RECORD.json');
    withFile(record, (p) => rmSync(p), () => refused({}, /no placeholder build with a record/));
    withFile(record, (p) => writeFileSync(p, readFileSync(p, 'utf8').replace('"clean": true', '"clean": false')), () => refused({}, /made from a source with uncommitted changes/));
    refused({ tag: 'v0.0.2-rc.1' }, /is version 0\.0\.1-rc\.1 \(code 101\), not 0\.0\.2-rc\.1/);
    refused({ tag: '0.0.1' }, /must start with "v"/, 2);
  });
  it('an altered, a missing and an unsigned input', () => {
    const apk = join(build, `PLACEHOLDER-DEBUG-SIGNED-golpo-open-${VERSION}-x86_64.apk`);
    withFile(apk, (p) => appendFileSync(p, 'x'), () => refused({}, /x86_64\.apk is not the file the build wrote/));
    withFile(apk, (p) => rmSync(p), () => refused({}, /x86_64\.apk is missing/));
    // unsigned, with a record that agrees: the check of task 2.4 still refuses it
    const record = join(build, 'BUILD-RECORD.json');
    withFile(record, () => withFile(apk, (p) => {
      writeApk(p, { abis: ['x86_64'], signer: 'DOES NOT VERIFY\n', signerExit: 1 });
      const json = JSON.parse(readFileSync(record, 'utf8'));
      json.files[`PLACEHOLDER-DEBUG-SIGNED-golpo-open-${VERSION}-x86_64.apk`] = spawnSync('shasum', ['-a', '256', p], { encoding: 'utf8' }).stdout.slice(0, 64);
      writeFileSync(record, JSON.stringify(json));
    }, () => refused({}, /the signature does not verify \(DOES NOT VERIFY\)/)), () => {});
  });
  it('a keystore that is missing, readable by others, in a repository, marked TEST ONLY, or not PKCS12', () => {
    refused({ key: { ...f.key, file: join(f.base, 'keys/none.p12') } }, /is not a file/);
    chmodSync(f.key.file, 0o644);
    refused({}, /can be read by others \(mode 644\)/);
    chmodSync(f.key.file, 0o600);
    mkdirSync(join(f.root, 'build'), { recursive: true });
    const inside = join(f.root, 'build/inside.p12');
    copyFileSync(f.key.file, inside);
    chmodSync(inside, 0o600);
    refused({ key: { ...f.key, file: inside } }, /inside a git working tree/);
    rmSync(inside);
    const marked = join(f.base, 'keys/test-only.p12');
    copyFileSync(f.key.file, marked);
    refused({ key: { ...f.key, file: marked } }, /marked TEST ONLY/);
    refused({ key: makeKeystore(f, { name: 'old.jks', type: 'JKS' }) }, /old JKS or JCEKS format/);
    const pem = join(f.base, 'keys/plain.pem');
    writeFileSync(pem, 'not a keystore', { mode: 0o600 });
    refused({ key: { ...f.key, file: pem } }, /is not a PKCS12 file/);
  });
  it('a password as an argument, without repeating it', () => {
    const typed = randomPassword();
    for (const extra of [[`--password=${typed}`], ['--ks-pass', typed]]) {
      const r = refused({ extra }, /a password is never an argument/, 2);
      assert.ok(!r.out.includes(typed));
    }
    const odd = refused({ extra: [typed] }, /one tag only/, 2);
    assert.ok(!odd.out.includes(typed));
  });
  it('no terminal and no --password-stdin', () => {
    refused({ args: signArgs(f) }, /no terminal to ask for the password on/, 2);
  });
});

describe('the published fingerprint is the debug key\'s', TIMEOUT, () => {
  it('is refused before the password is read', () => {
    const f = fixture({ published: '1a13f85953096911f077d26af80c5bdeb63590105214ba076603cdfe92c7f28f' });
    const r = runSign(f);
    assert.equal(r.code, 1);
    assert.match(r.out, /holds the fingerprint of the Android debug key/);
    assertNothingLeft(f);
  });
});

describe('refusals of the key itself', TIMEOUT, () => {
  const f = fixture();
  const refused = (options, pattern, leak) => {
    writeFileSync(f.toolLog, '');
    const r = runSign(f, options);
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, pattern);
    assert.ok(!f.calls().some((c) => c.args[0] === 'sign'), 'nothing was signed');
    assertNothingLeft(f);
    assertNoLeak(f, r.out, leak);
    return r;
  };
  it('a wrong and an empty password', () => {
    const typed = randomPassword();
    refused({ password: typed }, /the keystore password is wrong/, { extra: [typed] });
    refused({ password: '' }, /no password was given/);
  });
  it('another key than the published one, naming both fingerprints and not the owner\'s name', () => {
    const key = makeKeystore(f, { name: 'other.p12' });
    const r = refused({ key }, /this is not the release key/, { keys: [f.key, key] });
    assert.ok(r.out.includes(colons(key.sha256)) && r.out.includes(colons(f.key.sha256)));
    assert.doesNotMatch(r.out, /THROWAWAY/);
  });
  it('a debug key', () => {
    refused({ key: makeKeystore(f, { name: 'debug.p12', dname: 'CN=Android Debug, O=Android, C=US' }) }, /this is the Android debug key/);
  });
  it('a key marked TEST ONLY in its certificate or its alias', () => {
    refused({ key: makeKeystore(f, { name: 'a.p12', dname: 'CN=Golpo TEST ONLY' }) }, /marked TEST ONLY/);
    refused({ key: makeKeystore(f, { name: 'b.p12', aliases: ['test-only'] }) }, /marked TEST ONLY/);
  });
  it('several keys without --alias, and an unknown alias', () => {
    const key = makeKeystore(f, { name: 'two.p12', aliases: ['one', 'two'] });
    refused({ key }, /holds 2 keys: name one with --alias/);
    refused({ key, extra: ['--alias', 'three'] }, /no private key under the given alias/);
  });
});

describe('a failure during or after the signing leaves no signed file', TIMEOUT, () => {
  const f = fixture();
  afterEach(() => rmSync(f.faultFile, { force: true }));
  for (const [fault, pattern] of [
    ['fail:x86_64', /apksigner could not sign golpo-open-0\.0\.1-rc\.1-x86_64\.apk \(exit 1\)/],
    ['other-signer', /signed with certificate CD:CD.*not the published/],
    ['no-v3', /not signed with the schemes v2 and v3/],
    ['alter', /its contents differ from the placeholder's/],
  ]) {
    it(fault, () => {
      f.fault(fault);
      const r = runSign(f);
      assert.equal(r.code, 1, r.out);
      assert.match(r.out, pattern);
      assert.match(r.out, /no signed file was left/);
      assertNothingLeft(f);
      assertNoLeak(f, r.out); // the fake apksigner puts the password in its error text on purpose
    });
  }
});

/** Waits until the (hanging) fake apksigner has written a file: its process id. */
async function untilSigning(f, done) {
  let ended = null;
  done.then((r) => (ended = r));
  while (!existsSync(f.hanging) || readFileSync(f.hanging, 'utf8') === '') {
    assert.equal(ended, null, `it ended before the signing: ${ended?.out}`);
    await new Promise((r) => setTimeout(r, 20));
  }
  return Number(readFileSync(f.hanging, 'utf8'));
}

describe('stopped by a signal while signing', TIMEOUT, () => {
  const f = fixture();
  f.fault('hang');
  for (const [signal, code] of [['SIGINT', 130], ['SIGTERM', 143], ['SIGHUP', 129]]) {
    it(`${signal}: work folder, signed files and the running tool are gone`, async () => {
      rmSync(f.hanging, { force: true });
      const { child, done } = startSign(f);
      const toolPid = await untilSigning(f, done);
      // in the middle of the signing: nothing in the files and nothing in what `ps` shows
      const needles = [['password', Buffer.from(f.key.password)], ...keyNeedles(f.key)];
      assert.deepEqual(leaksIn(f.base, needles), []);
      const ps = spawnSync('ps', ['-axww', '-o', 'pid,args'], { encoding: 'utf8', maxBuffer: 1 << 26 }).stdout;
      assert.ok(ps.includes('sign-apk.mjs') && ps.includes('--ks-pass stdin'), 'ps sees the run');
      assert.ok(!ps.includes(f.key.password));
      const work = readdirSync(dirname(f.signed));
      assert.equal(work.length, 1);
      assert.equal(statSync(join(dirname(f.signed), work[0])).mode & 0o777, 0o700);
      child.kill(signal);
      const r = await done;
      assert.equal(r.code, code, r.out);
      assert.match(r.out, new RegExp(`stopped \\(${signal}\\); no signed file was left`));
      assertNothingLeft(f);
      assert.throws(() => process.kill(toolPid, 0), /ESRCH/);
      assertNoLeak(f, r.out);
    });
  }
  it('what a killed run left is removed by the next run', async () => {
    rmSync(f.hanging, { force: true });
    const { child, done } = startSign(f);
    await untilSigning(f, done);
    child.kill('SIGKILL');
    process.kill(Number(readFileSync(f.hanging, 'utf8')), 'SIGKILL');
    await done;
    assert.equal(readdirSync(dirname(f.signed)).length, 1, 'kill -9 leaves the work folder');
    assertNoLeak(f, '');
    rmSync(f.faultFile);
    const r = runSign(f);
    assert.equal(r.code, 0, r.out);
    assert.deepEqual(readdirSync(dirname(f.signed)), [VERSION]);
  });
});

describe('the prompt on a terminal', { ...TIMEOUT, skip: !existsSync('/usr/bin/expect') && 'needs /usr/bin/expect (part of macOS)' }, () => {
  const f = fixture();
  /** Types `answers` one after the other, each when the prompt appears: { code, out } with all the terminal showed. */
  const typed = (answers) => {
    const program = `set answers $env(ANSWERS)
unset env(ANSWERS)
set timeout 40
spawn -noecho bash ${signArgs(f).join(' ')}
foreach a $answers { expect "Keystore password"; expect "): "; send -- [subst -nocommands -novariables $a] }
expect eof
exit [lindex [wait] 3]
`;
    const r = spawnSync('/usr/bin/expect', ['-c', program], { cwd: f.base, encoding: 'utf8', env: { ...f.env, ANSWERS: answers.map((a) => `{${a}}`).join(' ') } });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  it('ctrl-C stops it, nothing is signed', () => {
    const r = typed(['abc\\003']);
    assert.equal(r.code, 130, r.out);
    assert.match(r.out, /stopped at the password/);
    assertNothingLeft(f);
  });
  it('three wrong passwords end it', () => {
    const wrong = randomPassword();
    const r = typed([`${wrong}\\r`, `${wrong}\\r`, `${wrong}\\r`]);
    assert.equal(r.code, 1, r.out);
    assert.match(r.out, /the keystore password is wrong/);
    assert.ok(!r.out.includes(wrong));
    assertNothingLeft(f);
  });
  it('asks again after a mistake, understands backspace and ctrl-U, and never shows what is typed', () => {
    const wrong = randomPassword();
    const r = typed([`${wrong}\\r`, `mistake\\025${f.key.password}x\\177\\r`]);
    assert.equal(r.code, 0, r.out);
    assert.match(r.out, /the password is wrong, once more/);
    assert.doesNotMatch(r.out, /mistake/);
    assertNoLeak(f, r.out, { extra: [wrong] });
    assert.deepEqual(readdirSync(f.signed).sort(), NAMES);
  });
});

describe('small parts', () => {
  it('reads the arguments', () => {
    assert.deepEqual(parseArgs([TAG, '--keystore', 'k', '--alias', 'a']), { passwordStdin: false, tag: TAG, keystore: 'k', alias: 'a' });
    assert.throws(() => parseArgs([TAG]), /usage: sign-apk\.sh/);
    assert.throws(() => parseArgs([TAG, '--keystore']), /needs a value/);
  });
  it('lists only private keys of a keystore, not trusted certificates', () => {
    const entry = (alias, type) => `Alias name: ${alias}\nEntry type: ${type}\nOwner: CN=x\n\t SHA256: ${'AB:'.repeat(31)}AB\n`;
    const r = parseKeytool(`Keystore type: PKCS12\n${entry('a', 'trustedCertEntry')}${entry('b', 'PrivateKeyEntry')}`);
    assert.deepEqual(r, { type: 'PKCS12', keys: [{ alias: 'b', owner: 'CN=x', sha256: 'ab'.repeat(32) }] });
  });
  it('two unreadable files never count as equal contents', () => assert.equal(sameContents('/nonexistent/a', '/nonexistent/b'), false));
});
