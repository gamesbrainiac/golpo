// The signing step (task 2.5) in a throwaway repository: a placeholder build by the fake flutter of
// android-open-fixture.mjs, REAL keystores made here at run time with keytool and random passwords, and a fake apksigner
// that opens the keystore with the password it is given (through the real keytool) and "signs" a stand-in APK.
// Every key is made in the fixture's temp folder and deleted with it; none is ever committed.
import { chmodSync, cpSync, existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { createPrivateKey, randomBytes } from 'node:crypto';
import { delimiter, join } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { FINGERPRINT_FILE } from '../android-open-check.mjs';
import { REAL_ROOT, createCommandFixture, runCommand, writeManifestDump } from './android-open-fixture.mjs';

export const TAG = 'v0.0.1-rc.1';
export const VERSION = '0.0.1-rc.1';
export const THROWAWAY = 'CN=MADE UP THROWAWAY KEY OF A TEST RUN';

const realKeytool = spawnSync('/bin/sh', ['-c', 'command -v keytool'], { encoding: 'utf8' }).stdout.trim();
export const randomPassword = () => randomBytes(18).toString('hex');

const program = (path, text) => {
  writeFileSync(path, text);
  chmodSync(path, 0o755);
};

export function git(f, ...args) {
  const r = spawnSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.invalid', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', ...args], { cwd: f.root, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`git ${args[0]}: ${r.stderr}`);
  return r.stdout.trim();
}

/** Makes a keystore: { file, password, sha256 }. Options: name, dname, type, mode, aliases, dir, keyArgs (EC: quick). */
export function makeKeystore(f, { name = 'throwaway.p12', dname = THROWAWAY, type = 'PKCS12', mode = 0o600, aliases = ['madeup'], dir = join(f.base, 'keys'), password = randomPassword(), keyArgs = ['-keyalg', 'EC', '-groupname', 'secp256r1'] } = {}) {
  mkdirSync(dir, { recursive: true });
  const file = join(dir, name);
  for (const alias of aliases) {
    const r = spawnSync(realKeytool, ['-genkeypair', '-storetype', type, '-keystore', file, '-alias', alias, ...keyArgs, '-validity', '2', '-dname', dname, '-storepass:env', 'P', '-keypass:env', 'P'], { encoding: 'utf8', env: { ...process.env, P: password } });
    if (r.status !== 0) throw new Error(`keytool: ${r.stdout}${r.stderr}`);
  }
  chmodSync(file, mode);
  const listed = spawnSync(realKeytool, ['-J-Duser.language=en', '-list', '-v', '-keystore', file], { encoding: 'utf8', input: `${password}\n` });
  return { file, password, sha256: /SHA256: ([0-9A-F:]+)/.exec(listed.stdout)[1].replaceAll(':', '').toLowerCase() };
}

/** Byte strings that only the private key or the keystore file hold, in the forms they could leak in. */
export function keyNeedles({ file, password }) {
  const pem = spawnSync('openssl', ['pkcs12', '-in', file, '-nocerts', '-nodes', '-passin', 'stdin'], { encoding: 'utf8', input: `${password}\n` }).stdout;
  const key = createPrivateKey(pem);
  const d = Buffer.from(key.export({ format: 'jwk' }).d, 'base64url');
  const pemLines = key.export({ format: 'pem', type: 'pkcs8' }).split('\n');
  const store = readFileSync(file);
  return [
    ['private key (bytes)', d.subarray(16, 48)],
    ['private key (hex)', Buffer.from(d.subarray(16, 48).toString('hex'))],
    ['private key (PEM line)', Buffer.from(pemLines[Math.floor(pemLines.length / 2)])],
    ['keystore (bytes)', store.subarray(200, 264)],
  ];
}

/**
 * The fixture: a committed repository with a placeholder build and a published fingerprint of `key` (or `published`).
 * Every call of keytool and apksigner is logged (arguments and environment) to f.toolLog. f.fault(text) makes the fake
 * apksigner misbehave: fail:<abi>, hang, other-signer, no-v3, alter.
 */
export function createSignFixture({ published } = {}) {
  const f = createCommandFixture();
  f.toolLog = join(f.base, 'tools.jsonl');
  f.faultFile = join(f.base, 'fault');
  f.hanging = join(f.base, 'hanging');
  f.tmp = join(f.base, 'tmp');
  mkdirSync(f.tmp);
  writeFileSync(f.toolLog, '');
  for (const n of ['sign-apk.sh', 'sign-apk.mjs', 'signing-command.mjs', 'release-signature.mjs', 'assets.mjs', 'altstore.mjs', 'no-binaries.mjs', 'schema']) cpSync(join(REAL_ROOT, 'tools/release', n), join(f.root, 'tools/release', n), { recursive: true });
  const record = (tool) => `import { appendFileSync } from 'node:fs';
appendFileSync(${JSON.stringify(f.toolLog)}, JSON.stringify({ tool: ${JSON.stringify(tool)}, args: process.argv.slice(2), env: process.env }) + '\\n');
`;
  const node = JSON.stringify(process.execPath);
  // keytool: logged, then the real one
  writeFileSync(join(f.base, 'keytool.mjs'), `${record('keytool')}
import { spawnSync } from 'node:child_process';
process.exit(spawnSync(${JSON.stringify(realKeytool)}, process.argv.slice(2), { stdio: 'inherit' }).status ?? 1);
`);
  program(join(f.bin, 'keytool'), `#!/usr/bin/env bash\nexec ${node} ${JSON.stringify(join(f.base, 'keytool.mjs'))} "$@"\n`);
  writeFileSync(join(f.base, 'apksigner.mjs'), `${record('apksigner')}
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
const args = process.argv.slice(2);
const apk = args.at(-1);
const entry = (name) => spawnSync('unzip', ['-p', apk, name], { encoding: 'utf8' });
if (args[0] === 'verify') {
  const signed = entry('META-INF/FAKE.SF');
  process.stdout.write(signed.status === 0 ? signed.stdout : entry('fake/signer.txt').stdout);
  process.exit(Number(entry('fake/signer-exit').stdout || 0));
}
const value = (flag) => args[args.indexOf(flag) + 1];
const fault = existsSync(${JSON.stringify(f.faultFile)}) ? readFileSync(${JSON.stringify(f.faultFile)}, 'utf8') : '';
const secret = readFileSync(0);
const listed = spawnSync(${JSON.stringify(realKeytool)}, ['-J-Duser.language=en', '-list', '-v', '-keystore', value('--ks'), '-alias', value('--ks-key-alias')], { encoding: 'utf8', input: secret });
if (listed.status !== 0) { console.error('Failed to load signer: ' + secret); process.exit(2); }
let sha = /SHA256: ([0-9A-F:]+)/.exec(listed.stdout)[1].replaceAll(':', '').toLowerCase();
if (fault === 'other-signer') sha = 'cd'.repeat(32);
if (fault.startsWith('fail:') && apk.includes(fault.slice(5))) { console.error('java.io.IOException near ' + secret); process.exit(1); }
const out = value('--out');
copyFileSync(apk, out);
const dir = mkdtempSync(join(process.env.TMPDIR, 'fake-'));
mkdirSync(join(dir, 'META-INF'));
writeFileSync(join(dir, 'META-INF/FAKE.SF'), 'Verified using v1 scheme (JAR signing): false\\nVerified using v2 scheme (APK Signature Scheme v2): true\\nVerified using v3 scheme (APK Signature Scheme v3): ' + (fault !== 'no-v3') + '\\nNumber of signers: 1\\nV3.0 Signer: certificate DN: CN=whoever\\nV3.0 Signer: certificate SHA-256 digest: ' + sha + '\\n');
if (fault === 'alter') writeFileSync(join(dir, 'classes2.dex'), 'something the placeholder does not hold');
spawnSync('zip', ['-q', '-r', '-D', out, '.'], { cwd: dir });
if (fault === 'hang') { writeFileSync(${JSON.stringify(f.hanging)}, String(process.pid)); setInterval(() => {}, 1000); }
`);
  program(join(f.sdk, 'build-tools/99.0.0/apksigner'), `#!/usr/bin/env bash\nexec ${node} ${JSON.stringify(join(f.base, 'apksigner.mjs'))} "$@"\n`);

  f.key = makeKeystore(f, { keyArgs: ['-keyalg', 'RSA', '-keysize', '2048'] });
  writeFileSync(join(f.root, '.gitignore'), 'build/\n');
  const text = published ?? f.key.sha256;
  if (text !== null) writeFileSync(join(f.root, FINGERPRINT_FILE), `# made up by a test run\n${text}\n`);
  git(f, 'init', '-q');
  git(f, 'add', '-A');
  git(f, 'commit', '-q', '-m', 'fixture');
  const built = runCommand(f, [TAG]);
  if (built.code !== 0) throw new Error(built.out);
  f.signed = join(f.root, 'build/release/android-open-signed', VERSION);
  f.fault = (t) => writeFileSync(f.faultFile, t);
  f.calls = () => readFileSync(f.toolLog, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
  f.env = {
    ...process.env, PATH: `${f.bin}${delimiter}${process.env.PATH}`, ANDROID_HOME: f.sdk, ANDROID_SDK_ROOT: '', TMPDIR: f.tmp,
    GOLPO_MANIFEST_DUMP: writeManifestDump(join(f.base, 'manifest-dump.txt')),
  };
  return f;
}

const script = (f) => join(f.root, 'tools/release/sign-apk.sh');
export const signArgs = (f, { key = f.key, tag = TAG, extra = [] } = {}) => [script(f), tag, '--keystore', key.file, ...extra];

/** Runs the signing step with the password on standard input: { code, out }. */
export function runSign(f, { key = f.key, password = key.password, tag, extra = [], env = {}, args } = {}) {
  const r = spawnSync('bash', args ?? signArgs(f, { key, tag, extra: ['--password-stdin', ...extra] }), { cwd: f.base, encoding: 'utf8', input: `${password}\n`, env: { ...f.env, ...env } });
  return { code: r.status, out: r.stdout + r.stderr };
}

/** Starts it without waiting: { child, done: Promise<{ code, out }> }. */
export function startSign(f) {
  const child = spawn('bash', signArgs(f, { extra: ['--password-stdin'] }), { cwd: f.base, env: f.env });
  let out = '';
  child.stdout.on('data', (d) => (out += d));
  child.stderr.on('data', (d) => (out += d));
  child.stdin.end(`${f.key.password}\n`);
  return { child, done: new Promise((r) => child.on('close', (code) => r({ code, out }))) };
}

/** Every regular file under `dir`. */
export function filesUnder(dir) {
  if (!existsSync(dir)) return [];
  return readdirSync(dir, { recursive: true }).map((n) => join(dir, n)).filter((p) => statSync(p, { throwIfNoEntry: false })?.isFile());
}

/** Files under `dir` (the keystores aside) that hold one of the needles: ["<what> in <file>"]. */
export function leaksIn(dir, needles) {
  const found = [];
  for (const file of filesUnder(dir)) {
    if (file.includes('/keys/')) continue;
    const bytes = readFileSync(file);
    for (const [what, needle] of needles) if (bytes.includes(needle)) found.push(`${what} in ${file}`);
  }
  return found;
}
