// Tasks 2.7 and 4.18: the owner's key runbook in docs/releasing.md (`npm test -- release-key-runbook`). Its commands are run
// by the rehearsal with throwaway keys named TEST ONLY; what they make is then held against what the signing steps refuse.
import assert from 'node:assert/strict';
import { createHash, createPrivateKey } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, describe, it } from 'node:test';
import { FINGERPRINT_FILE, readPublishedFingerprint } from '../android-open-check.mjs';
import { PUBLIC_KEY_FILE, publicKeyLine, rawPublicKey } from '../release-signature.mjs';
import { RUNBOOK, TEST_NAME, missingLine, parseRunbook, rehearse, unsafe } from '../rehearse-key.mjs';
import { tempDir } from './android-open-fixture.mjs';
import { TAG, createReadyFixture } from './provenance-fixture.mjs';
import { createSignFixture, git, runSign } from './sign-apk-fixture.mjs';

const TIMEOUT = { timeout: 120_000 };
const text = readFileSync(RUNBOOK, 'utf8');
const base = tempDir('golpo-runbook-test-');
after(() => rmSync(base, { recursive: true, force: true }));
const small = (command, notes = '') => `<!-- runbook:start -->\n${notes}\n\`\`\`sh no-check\n${command}\n\`\`\`\n<!-- runbook:end -->\n`;

describe('the runbook', TIMEOUT, () => {
  it('works as written, its keys are what the two signing commands ask for, and existing keys are not touched', () => {
    // a home that already holds a "real" key at the runbook's own path
    const home = join(base, 'home');
    mkdirSync(join(home, 'golpo-keys'), { recursive: true });
    const decoy = join(home, 'golpo-keys/golpo-open-release.p12');
    writeFileSync(decoy, 'stands for the real key');
    chmodSync(decoy, 0o400);
    const decoySigning = join(home, 'golpo-keys/golpo-release.key');
    writeFileSync(decoySigning, 'stands for the real signing key', { mode: 0o400 });
    const tmp = join(base, 'tmp');
    mkdirSync(tmp);
    const saved = { HOME: process.env.HOME, TMPDIR: process.env.TMPDIR };
    const lines = [];
    let made;
    let signingKey;
    try {
      Object.assign(process.env, { HOME: home, TMPDIR: tmp });
      rehearse({
        text,
        say: (t) => lines.push(t),
        inspect: ({ home: used, repo, keys, stick, password }) => {
          assert.ok(used.startsWith(tmp) && keys === join(used, 'golpo-keys'));
          const file = join(keys, 'golpo-open-release.p12');
          assert.equal(statSync(file).mode & 0o777, 0o600);
          assert.equal(statSync(keys).mode & 0o777, 0o700);
          const published = readPublishedFingerprint(repo);
          assert.equal(published.state, 'ok');
          assert.deepEqual(spawnSync('git', ['-C', repo, 'show', '--name-only', '--format=', 'HEAD'], { encoding: 'utf8' }).stdout.trim().split('\n').sort(), [PUBLIC_KEY_FILE, FINGERPRINT_FILE].sort());
          const signing = join(keys, 'golpo-release.key');
          assert.equal(statSync(signing).mode & 0o777, 0o600);
          assert.ok(existsSync(join(stick, 'golpo-release.key')));
          const text = readFileSync(signing, 'utf8');
          const raw = rawPublicKey(createPrivateKey({ key: text, passphrase: password }));
          // the last command that writes it is the one of "Replace the signing key"
          assert.equal(readFileSync(join(repo, PUBLIC_KEY_FILE), 'utf8').split('\n').slice(-2).join('\n'), publicKeyLine(raw));
          signingKey = { text, passphrase: password, raw };
          made = { bytes: readFileSync(file), password, sha256: published.fingerprint, copy: existsSync(join(stick, 'golpo-open-release.p12')) };
        },
      });
    } finally {
      Object.assign(process.env, saved);
    }
    assert.ok(made.copy);
    assert.ok(!lines.join('\n').includes(made.password), 'the password is not printed');
    assert.equal(readFileSync(decoy, 'utf8'), 'stands for the real key');
    assert.equal(readFileSync(decoySigning, 'utf8'), 'stands for the real signing key');
    assert.deepEqual(readdirSync(join(home, 'golpo-keys')).sort(), ['golpo-open-release.p12', 'golpo-release.key']);
    assert.deepEqual(readdirSync(home), ['golpo-keys']);
    assert.deepEqual(readdirSync(tmp), [], 'nothing of the rehearsal is left');

    // The signing step takes the file, its mode, format and password, and stops only at the mark TEST ONLY.
    const f = createSignFixture({ published: made.sha256 });
    try {
      const file = join(f.base, 'golpo-open-release.p12');
      writeFileSync(file, made.bytes, { mode: 0o600 });
      const r = runSign(f, { key: { file, password: made.password } });
      assert.equal(r.code, 1);
      assert.match(r.out, /this key is marked TEST ONLY; a release is never signed with it/);
    } finally {
      f.cleanup();
    }

    // The same for the signing key; and without the mark it signs a release, so the mark is the only thing in its way.
    const g = createReadyFixture();
    try {
      const line = publicKeyLine(signingKey.raw);
      writeFileSync(join(g.root, PUBLIC_KEY_FILE), line);
      git(g, 'commit', '-q', '-a', '-m', 'the key of the rehearsal');
      git(g, 'tag', '-f', TAG);
      g.writeIdentity();
      for (const n of ['provenance.json', 'SHA256SUMS', 'golpo-release.pub']) rmSync(join(g.release, n));
      for (const r of [g.write(), g.sums()]) assert.equal(r.code, 0, r.out);
      const file = join(g.base, 'golpo-release.key');
      writeFileSync(file, signingKey.text, { mode: 0o600 });
      const key = { file, passphrase: signingKey.passphrase };
      const refused = g.sign({ key });
      assert.equal(refused.code, 1);
      assert.match(refused.out, /the key file is marked TEST ONLY; a release is never signed with it/);
      assert.match(signingKey.text, /TEST ONLY/);
      writeFileSync(file, signingKey.text.replace(/TEST ONLY/g, 'unmarked'));
      const signed = g.sign({ key });
      assert.equal(signed.code, 0, signed.out);
      assert.equal(g.verify().code, 0);
    } finally {
      g.cleanup();
    }
  });

  it('chooses the key the documentation promises and never a password on a command line', () => {
    const steps = parseRunbook(text);
    const create = steps.filter((s) => s.script.includes('-genkeypair'));
    assert.equal(create.length, 1);
    assert.match(create[0].script, /-storetype PKCS12 .*-keyalg RSA -keysize 4096 -validity 10000 /);
    assert.deepEqual(unsafe(steps), []);
    assert.deepEqual(steps.filter((s) => s.skip).map((s) => s.script.split(' ')[0]), ['tools/release/sign-apk.sh', 'tools/release/sign-release.sh'], 'only the signing itself is not rehearsed');
  });
});

describe('the rehearsal', TIMEOUT, () => {
  const hash = () => createHash('sha256').update(readdirSync(base).sort().join()).digest('hex');
  it('runs nothing when a command could reach another place', () => {
    const before = hash();
    for (const bad of [
      `touch ${base}/x`, 'touch "$HOME/x"', 'cat ~/.keystore', 'cp "$KEYS/a" ../b', 'keytool -list', 'keytool -list -keystore other.p12',
      'keytool -list -storepass abcdef -keystore "$KEYS/a"', 'sudo ls', 'git push', 'ls # all',
      'tools/release/sign-release.sh new-key --key other.key --name x', 'tools/release/sign-release.sh v1.4.0 --dir x --key "$KEYS/a"',
      'tools/release/sign-release.sh public-key --passphrase=abc --key "$KEYS/a"', 'ls\nls', 'cat $(ls)',
    ]) assert.throws(() => rehearse({ text: small(bad) }), /nothing was run/, bad);
    assert.equal(hash(), before);
    assert.throws(() => rehearse({ text: small(`KEYS="${base}/keys"`) }), /not in the temp HOME/);
    assert.throws(() => rehearse({ text: small('KEYS="$HOME/../keys"') }), /not in the temp HOME/);
  });
  it('fails when a command fails, when the page promises another output, and on a note it does not know', () => {
    assert.throws(() => rehearse({ text: small('ls missing-file') }), /exit/);
    assert.throws(() => rehearse({ text: small('echo one').replace('<!-- runbook:end', '```text\ntwo\n```\n<!-- runbook:end') }), /you see "two"/);
    assert.throws(() => rehearse({ text: small('ls', '<!-- rehearsal: skipp, no -->') }), /unknown rehearsal note/);
    assert.throws(() => rehearse({ text: 'nothing' }), /no runbook/);
    assert.equal(missingLine(['a…c', 'd'], 'abc\nd'), null);
    assert.equal(missingLine(['d', 'a'], 'a\nd'), 'a');
  });
  it('the comparison of the signing key says SAME only for the published one', () => {
    const compare = parseRunbook(text).find((s) => s.script.includes('echo "SAME SIGNING KEY"')).script;
    const block = (command, types = '') => `${types && `<!-- rehearsal: types ${types} -->\n`}\`\`\`sh no-check\n${command}\n\`\`\`\n`;
    const publish = (key) => `tools/release/sign-release.sh public-key --key "$KEYS/${key}.key" > tools/release/golpo-release.pub`;
    const newKey = (key) => block(`tools/release/sign-release.sh new-key --key "$KEYS/${key}.key" --name "$NAME"`, 'password, password');
    const run = (...published) => rehearse({
      text: `<!-- runbook:start -->\n${block('KEYS="$HOME/keys"')}${block('STICK="x"')}${block('NAME="x"')}${block('mkdir -m 700 "$KEYS"')}${newKey('golpo-release')}${newKey('other')}${block('cp "$KEYS/golpo-release.key" "$STICK/"')}${published.join('')}${block(compare, 'password')}\`\`\`text\nSAME SIGNING KEY\n\`\`\`\n<!-- runbook:end -->\n`,
    });
    assert.doesNotThrow(() => run(block(publish('golpo-release'), 'password')));
    const notSame = (e) => e.message.includes(compare) && /exit [1-9]/.test(e.message) && !/^SAME/m.test(e.message);
    assert.throws(() => run(block(publish('other'), 'password')), notSame, 'another key');
    assert.throws(() => run(), notSame, 'nothing published');
    assert.throws(() => run(block(publish('golpo-release'), 'password'), block('rm "$STICK/golpo-release.key"')), notSame, 'no copy');
  });
  it('the comparison step tells another key and an unreadable copy apart from the right one', () => {
    const compare = parseRunbook(text).find((s) => s.script.includes('echo "SAME KEY"')).script;
    const dir = join(base, 'compare');
    mkdirSync(join(dir, 'tools/release'), { recursive: true });
    writeFileSync(join(dir, FINGERPRINT_FILE), `${'AB:'.repeat(31)}AB\n`);
    const check = () => spawnSync('bash', ['-c', compare], { cwd: dir, encoding: 'utf8', env: { ...process.env, KEYS: dir } });
    assert.doesNotMatch(check().stdout, /SAME KEY/, 'no file');
    const r = spawnSync('keytool', ['-genkeypair', '-storetype', 'PKCS12', '-keystore', join(dir, 'test-only.p12'), '-alias', 'a', '-keyalg', 'EC', '-dname', `CN=${TEST_NAME}`], { input: 'made-up-pass\nmade-up-pass\n' });
    assert.equal(r.status, 0);
    assert.equal(spawnSync('keytool', ['-exportcert', '-rfc', '-keystore', join(dir, 'test-only.p12'), '-alias', 'a', '-file', join(dir, 'check.cer')], { input: 'made-up-pass\n' }).status, 0);
    const other = check();
    assert.doesNotMatch(other.stdout, /SAME KEY/, 'another key');
    assert.match(other.stdout, /^>/m);
  });
});
