// Task 2.7: the secret scan finds keystores by name and by content (`npm test -- keystore-scan`). The keystores are made
// here with keytool, named TEST ONLY, in a temp folder that is deleted; git runs in throwaway repositories with no
// setting of the machine. Needs the real gitleaks, lefthook, keytool and git.
import assert from 'node:assert/strict';
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { after, before, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { ALLOWED, judge, keystoreKind } from '../../hooks/keystore-scan.mjs';
import { tempDir } from './android-open-fixture.mjs';
import { makeKeystore } from './sign-apk-fixture.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const TIMEOUT = { timeout: 60_000 };
const base = tempDir('golpo-keystore-scan-');
after(() => rmSync(base, { recursive: true, force: true }));

const env = { ...process.env, GIT_CONFIG_GLOBAL: '/dev/null', GIT_CONFIG_SYSTEM: '/dev/null', GIT_CEILING_DIRECTORIES: base, GIT_AUTHOR_NAME: 't', GIT_AUTHOR_EMAIL: 't@example.invalid', GIT_COMMITTER_NAME: 't', GIT_COMMITTER_EMAIL: 't@example.invalid' };
for (const k of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GITLEAKS_CONFIG', 'GITLEAKS_CONFIG_TOML']) delete env[k];
const run = (cwd, cmd, ...args) => {
  const r = spawnSync(cmd, args, { cwd, env, encoding: 'utf8' });
  return { code: r.status, out: r.stdout + r.stderr };
};
const ok = (cwd, ...args) => {
  const r = run(cwd, 'git', ...args);
  assert.equal(r.code, 0, `git ${args.join(' ')}: ${r.out}`);
  return r.out.trim();
};

/** A repository with the project's hook files; with `hook` the real pre-commit hook is installed in it. */
function repository(name, { hook = false } = {}) {
  const dir = join(base, name);
  mkdirSync(join(dir, 'tools'), { recursive: true });
  cpSync(join(root, 'tools/hooks'), join(dir, 'tools/hooks'), { recursive: true });
  for (const f of ['tools/versions.env', 'lefthook.yml', '.gitleaks.toml']) cpSync(join(root, f), join(dir, f));
  ok(dir, 'init', '-q', '-b', 'main', '.');
  ok(dir, 'add', '-A');
  ok(dir, 'commit', '-qm', 'base');
  if (hook) assert.equal(run(dir, 'bash', 'tools/hooks/install.sh').code, 0);
  return dir;
}
const scan = (dir, ...args) => run(dir, 'bash', 'tools/hooks/secret-scan.sh', ...args);

const kinds = {};
before(() => {
  const make = (name, type) => readFileSync(makeKeystore({ base }, { name, type, dname: 'CN=TEST ONLY', aliases: ['test-only'], ...(type === 'PKCS12' ? {} : { keyArgs: ['-keyalg', 'RSA', '-keysize', '2048'] }) }).file);
  kinds.PKCS12 = make('test-only.p12', 'PKCS12');
  kinds.JKS = make('test-only.jks', 'JKS');
  kinds.JCEKS = make('test-only.jceks', 'JCEKS');
});

describe('what counts as a keystore', TIMEOUT, () => {
  it('PKCS12, JKS and JCEKS are known by their content', () => {
    for (const [kind, bytes] of Object.entries(kinds)) assert.equal(keystoreKind(bytes), kind);
    // the other length forms of the same file: 81 xx, and BER without a length
    const oid = Buffer.from('06092a864886f70d010701', 'hex');
    assert.equal(keystoreKind(Buffer.concat([Buffer.from('3081f002010330 81e0'.replace(' ', ''), 'hex'), oid])), 'PKCS12');
    assert.equal(keystoreKind(Buffer.concat([Buffer.from('30800201033080', 'hex'), oid])), 'PKCS12');
  });
  it('certificates, keys in other forms, zips, images, text and short files are not', () => {
    for (const hex of ['', '30', '3082', '308209ea0201', '3082031930820201a003020102', '308204bd020100300d06092a864886f70d01010105', '504b030414000000', '89504e470d0a1a0a', 'cafebabe00000034', 'feedfeed00000009', '3082010002010330820100 0609'.replace(' ', '')]) {
      assert.equal(keystoreKind(Buffer.from(hex, 'hex')), null, hex);
    }
    assert.equal(keystoreKind(Buffer.from('a line of text\n')), null);
  });
  it('the names count whatever is inside, and an exemption is one exact path', () => {
    for (const n of ['a.p12', 'x/B.PFX', 'x/y.jks', 'release.keystore', 'k.jceks', 'k.bks']) assert.ok(judge(n, Buffer.from('text')), n);
    for (const n of ['a.p12.md', 'keystore', 'jks/notes.txt', 'keystore-scan.mjs']) assert.equal(judge(n, Buffer.from('text')), null, n);
    assert.equal(judge('fixtures/k.p12', kinds.PKCS12, ['fixtures/k.p12']), null);
    assert.ok(judge('fixtures/other.p12', kinds.PKCS12, ['fixtures/k.p12']));
    for (const p of ALLOWED) assert.ok(existsSync(join(root, p)) && !/[*?\\^$|]/.test(p), `${p}: an exemption is the exact path of a file that exists`);
  });
});

describe('the commit hook', TIMEOUT, () => {
  const planted = [
    ['a keystore under an innocent name', 'docs/holiday.png', () => kinds.PKCS12, /docs\/holiday\.png {2}\(keystore, by its content: PKCS12\)/],
    ['a JKS file without an extension', 'notes', () => kinds.JKS, /notes {2}\(keystore, by its content: JKS\)/],
    ['a file with a keystore name', 'release.keystore', () => 'nothing yet\n', /release\.keystore {2}\(keystore, by its name\)/],
    ['a PKCS12 file as base64 text', 'ci.txt', () => `KEY=${kinds.PKCS12.toString('base64')}\n`, /ci\.txt:1 {2}\(keystore-base64\)/],
    ['a JKS file as wrapped base64', 'ci.yml', () => `key: |\n  ${kinds.JKS.toString('base64').match(/.{1,64}/g).join('\n  ')}\n`, /ci\.yml:2 {2}\(keystore-base64\)/],
  ];
  it('refuses each planted keystore, names the file and prints nothing of it', () => {
    const dir = repository('hook', { hook: true });
    for (const [what, path, content, expected] of planted) {
      mkdirSync(dirname(join(dir, path)), { recursive: true });
      writeFileSync(join(dir, path), content());
      ok(dir, 'add', '-f', path);
      const r = run(dir, 'git', 'commit', '-qm', 'an innocent change');
      assert.equal(r.code, 1, `${what}: ${r.out}`);
      assert.match(r.out, expected, what);
      assert.match(r.out, /commit REFUSED/);
      for (const bytes of Object.values(kinds)) assert.ok(!r.out.includes(bytes.toString('base64').slice(0, 24)), `${what}: content printed`);
      assert.equal(ok(dir, 'rev-list', '--count', 'HEAD'), '1', what);
      ok(dir, 'rm', '-qf', '--cached', path);
      rmSync(join(dir, path));
    }
  });
  it('refuses a rename into a keystore name, and lets a deletion and ordinary files through', () => {
    const dir = repository('moves', { hook: true });
    writeFileSync(join(dir, 'signing-fingerprint.txt'), `${'AB:'.repeat(31)}AB\n`);
    writeFileSync(join(dir, 'old.p12'), kinds.PKCS12);
    ok(dir, 'add', '-f', 'signing-fingerprint.txt');
    assert.equal(run(dir, 'git', 'commit', '-qm', 'fingerprint').out, '');
    ok(dir, 'add', '-f', 'old.p12');
    ok(dir, 'commit', '--no-verify', '-qm', 'planted');
    ok(dir, 'rm', '-q', 'old.p12');
    assert.equal(run(dir, 'git', 'commit', '-qm', 'remove it').code, 0);
    ok(dir, 'mv', 'signing-fingerprint.txt', 'x.jks');
    assert.match(run(dir, 'git', 'commit', '-qm', 'rename').out, /x\.jks {2}\(keystore, by its name\)/);
  });
});

describe('the scan before a push', TIMEOUT, () => {
  it('finds a keystore that a later commit removed again, one that only a merge added, and names the commit', () => {
    const dir = repository('push');
    const start = ok(dir, 'rev-parse', 'HEAD');
    writeFileSync(join(dir, 'photo.jpg'), kinds.PKCS12);
    ok(dir, 'add', '-A');
    ok(dir, 'commit', '-qm', 'photo');
    const bad = ok(dir, 'rev-parse', 'HEAD');
    ok(dir, 'rm', '-q', 'photo.jpg');
    ok(dir, 'commit', '-qm', 'no photo');
    const clean = ok(dir, 'rev-parse', 'HEAD');
    const r = scan(dir, '--range', `${start}..HEAD`);
    assert.equal(r.code, 1);
    assert.match(r.out, new RegExp(`photo\\.jpg {2}\\(keystore, by its content: PKCS12; commit ${bad.slice(0, 10)}\\)`));
    assert.match(r.out, /Do not push/);

    ok(dir, 'checkout', '-q', '-b', 'side', start);
    ok(dir, 'commit', '-q', '--allow-empty', '-m', 'side');
    ok(dir, 'checkout', '-q', 'main');
    ok(dir, 'merge', '-q', '--no-commit', '--no-ff', 'side');
    writeFileSync(join(dir, 'evil.bin'), kinds.JKS);
    ok(dir, 'add', '-A');
    ok(dir, 'commit', '-qm', 'merge side');
    assert.match(scan(dir, '--range', `${clean}..HEAD`).out, /evil\.bin {2}\(keystore, by its content: JKS/);
    assert.match(scan(dir, '--all').out, /evil\.bin[\s\S]*photo\.jpg/);
  });
  it('a clean range passes; a base it does not know, an option or a missing argument is refused, not passed', () => {
    const dir = repository('clean');
    ok(dir, 'commit', '-q', '--allow-empty', '-m', 'two');
    const good = scan(dir, '--range', 'HEAD~1..HEAD');
    assert.equal(good.code, 0, good.out);
    assert.match(good.out, /nothing found in 1 commits/);
    for (const args of [['--range', 'origin/main..HEAD'], ['--range', '--output=x..HEAD'], ['--range', 'HEAD'], ['--range'], ['--everything']]) assert.equal(scan(dir, ...args).code, 1, args.join(' '));
  });
});
