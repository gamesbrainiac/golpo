// A throwaway repository with a tagged release folder (task 4.4): stand-in APKs "signed" with a made-up certificate, a
// build identity as the build step of task 4.6 will write it, and REAL ed25519 keys with random passphrases, made at run
// time in the fixture's temp folder and deleted with it; none is ever committed.
import { chmodSync, cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createHash, generateKeyPairSync } from 'node:crypto';
import { delimiter, dirname, join } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { FINGERPRINT_FILE } from '../android-open-check.mjs';
import { PUBLIC_KEY_FILE, publicKeyLine, rawPublicKey } from '../release-signature.mjs';
import { IDENTITY_NAME, PIN_FILES } from '../provenance.mjs';
import { REAL_ROOT, createCommandFixture, writeFour, writeManifestDump } from './android-open-fixture.mjs';
import { git, randomPassword } from './sign-apk-fixture.mjs';

export const TAG = 'v0.0.1-rc.1';
export const VERSION = '0.0.1-rc.1';
export const RUN = '20270115T093000Z-1a2b3c4d';
const CERTIFICATE = 'ab'.repeat(32);
const RELEASE_SIGNER = `V3.0 Signer: certificate DN: CN=whoever\nV3.0 Signer: certificate SHA-256 digest: ${CERTIFICATE}\n`;
const TOOLS = ['sign-release.sh', 'sign-release.mjs', 'signing-command.mjs', 'release-key.mjs', 'release-signature.mjs', 'provenance.mjs', 'assets.mjs', 'altstore.mjs', 'no-binaries.mjs', 'schema'];

/** A throwaway key: { file, passphrase, raw, needles }. `needles` are the forms in which the private half could leak. */
export function makeKey(f, { name = 'throwaway.key', dir = join(f.base, 'keys'), type = 'ed25519', mode = 0o600, before = '', encrypted = true, passphrase = randomPassword() } = {}) {
  const { privateKey } = generateKeyPairSync(type);
  mkdirSync(dir, { recursive: true });
  const file = join(dir, name);
  writeFileSync(file, before + privateKey.export({ type: 'pkcs8', format: 'pem', ...(encrypted ? { cipher: 'aes-256-cbc', passphrase } : {}) }));
  chmodSync(file, mode);
  const seed = Buffer.from(privateKey.export({ format: 'jwk' }).d, 'base64url');
  const needles = [
    ['passphrase', Buffer.from(passphrase)],
    ['private key (bytes)', seed],
    ['private key (hex)', Buffer.from(seed.toString('hex'))],
    ['private key (base64)', Buffer.from(seed.toString('base64').slice(0, 40))],
    ['private key (PEM line)', Buffer.from(privateKey.export({ type: 'pkcs8', format: 'pem' }).split('\n')[1])],
  ];
  return { file, passphrase, raw: type === 'ed25519' ? rawPublicKey(privateKey) : null, needles };
}

/** The fixture. `f.release` is the folder with the four APKs, `f.identity()` the identity as an object. */
export function createReleaseFixture() {
  const f = createCommandFixture();
  f.tmp = join(f.base, 'tmp');
  mkdirSync(f.tmp);
  for (const n of TOOLS) cpSync(join(REAL_ROOT, 'tools/release', n), join(f.root, 'tools/release', n), { recursive: true });
  for (const n of PIN_FILES) {
    mkdirSync(dirname(join(f.root, n)), { recursive: true });
    cpSync(join(REAL_ROOT, n), join(f.root, n));
  }
  f.key = makeKey(f);
  writeFileSync(join(f.root, '.gitignore'), 'build/\n');
  writeFileSync(join(f.root, FINGERPRINT_FILE), `${CERTIFICATE}\n`);
  writeFileSync(join(f.root, PUBLIC_KEY_FILE), publicKeyLine(f.key.raw));
  git(f, 'init', '-q');
  git(f, 'add', '-A');
  git(f, 'commit', '-q', '-m', 'fixture');
  git(f, 'tag', TAG);

  const build = join(f.root, 'build/release', VERSION);
  f.release = join(build, 'public');
  mkdirSync(f.release, { recursive: true });
  const signer = { signer: RELEASE_SIGNER };
  writeFour(f.release, { prefix: '', overrides: { universal: signer, 'arm64-v8a': signer, 'armeabi-v7a': signer, x86_64: signer } });
  writeFileSync(join(f.release, `golpo-open-${VERSION}.ipa`), 'a stand-in IPA');
  f.identityFile = join(build, IDENTITY_NAME);
  const pins = Object.fromEntries([...readFileSync(join(f.root, 'tools/versions.env'), 'utf8').matchAll(/^(\w+)=(.*)$/gm)].map((m) => [m[1], m[2]]));
  f.identity = () => ({
    format: 1,
    tag: TAG,
    commit: git(f, 'rev-parse', 'HEAD'),
    run: RUN,
    toolchain: { flutter: pins.FLUTTER_VERSION, dart: pins.DART_VERSION, node: pins.NODE_VERSION, jdk: `${pins.JDK_VERSION}.0.12`, androidBuildTools: pins.ANDROID_BUILD_TOOLS, xcode: '26.2' },
    pinFiles: Object.fromEntries(PIN_FILES.map((n) => [n, createHash('sha256').update(readFileSync(join(f.root, n))).digest('hex')])),
  });
  f.writeIdentity = (value = f.identity()) => writeFileSync(f.identityFile, typeof value === 'string' ? value : JSON.stringify(value));
  f.writeIdentity();

  // every git call is logged with its arguments and its environment
  f.toolLog = join(f.base, 'tools.jsonl');
  writeFileSync(f.toolLog, '');
  const realGit = spawnSync('/bin/sh', ['-c', 'command -v git'], { encoding: 'utf8' }).stdout.trim();
  writeFileSync(join(f.bin, 'git'), `#!/usr/bin/env bash\n{ printf '%s ' git "$@"; echo; env; } >> ${JSON.stringify(f.toolLog)}\nexec ${JSON.stringify(realGit)} "$@"\n`);
  chmodSync(join(f.bin, 'git'), 0o755);
  f.env = { ...process.env, PATH: `${f.bin}${delimiter}${process.env.PATH}`, ANDROID_HOME: f.sdk, ANDROID_SDK_ROOT: '', TMPDIR: f.tmp, GOLPO_MANIFEST_DUMP: writeManifestDump(join(f.base, 'manifest-dump.txt')) };

  const node = (script, args) => {
    const r = spawnSync(process.execPath, [join(f.root, 'tools/release', script), ...args], { cwd: f.base, encoding: 'utf8', env: f.env });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  f.write = (tag = TAG) => node('provenance.mjs', ['write', '--dir', f.release, '--tag', tag]);
  f.sums = () => node('assets.mjs', ['sums', '--dir', f.release, '--version', VERSION]);
  f.verify = ({ dir = f.release, tag = TAG, extra = [] } = {}) => node('provenance.mjs', ['verify', '--dir', dir, '--tag', tag, ...extra]);
  f.script = join(f.root, 'tools/release/sign-release.sh');
  f.signArgs = ({ key = f.key, tag = TAG, dir = f.release, extra = [] } = {}) => [f.script, tag, '--dir', dir, '--key', key.file, ...extra];
  f.sign = ({ key = f.key, passphrase = key.passphrase, args, ...rest } = {}) => {
    const r = spawnSync('bash', args ?? f.signArgs({ key, ...rest, extra: ['--passphrase-stdin', ...(rest.extra ?? [])] }), { cwd: f.base, encoding: 'utf8', input: `${passphrase}\n`, env: f.env });
    return { code: r.status, out: r.stdout + r.stderr };
  };
  /** Starts it with an open standard input: { child, ready (it waits for the passphrase), done }. */
  f.startSign = () => {
    const child = spawn('bash', f.signArgs({ extra: ['--passphrase-stdin'] }), { cwd: f.base, env: f.env });
    let out = '';
    let isReady;
    const ready = new Promise((r) => (isReady = r));
    const read = (d) => {
      out += d;
      if (out.includes('now the key')) isReady();
    };
    child.stdout.on('data', read);
    child.stderr.on('data', read);
    child.stdin.on('error', () => {});
    return { child, ready, done: new Promise((r) => child.on('close', (code) => (isReady(), r({ code, out })))) };
  };
  f.removeSignatures = () => ['SHA256SUMS.sig', 'provenance.json.sig'].forEach((n) => rmSync(join(f.release, n), { force: true }));
  return f;
}

/** A fixture whose folder is ready to be signed. */
export function createReadyFixture() {
  const f = createReleaseFixture();
  for (const r of [f.write(), f.sums()]) if (r.code !== 0) throw new Error(r.out);
  return f;
}
