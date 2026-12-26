// The signing step of the open edition (add-open-distribution task 2.5, design D2 and D5). Start it through
// tools/release/sign-apk.sh, which turns core dumps off; only the owner runs it, on the owner's Mac.
//
//   sign-apk.sh <tag> --keystore FILE [--alias NAME] [--in DIR] [--out DIR] [--password-stdin]
//     <tag>             v1.4.0 or v1.5.0-rc.1: must be the version of the placeholder build
//     --keystore FILE   the owner's key: a PKCS12 keystore (an encrypted file), readable by the owner only, outside
//                       every git working tree
//     --alias NAME      only when the keystore holds more than one key
//     --in DIR          the placeholder build (default build/release/android-open)
//     --out DIR         the folder to create (default build/release/android-open-signed/<version>); must not exist
//     --password-stdin  the password is the first line of standard input (for the tests and a calling script);
//                       without it the command asks on the terminal and shows nothing while typing
//   Exit 0 signed and checked, 1 refused or failed (no signed file is left), 2 usage, 128+n stopped by signal n.
//
// HOW THE KEY AND THE PASSWORD TRAVEL
// - The key is never decrypted to disk, so no tmpfs is needed (macOS has none): apksigner opens the encrypted keystore
//   itself and holds the key in its own memory.
// - The password goes from the terminal into one buffer of this process and from there through a pipe to the standard
//   input of keytool (reads the certificate) and apksigner. It is never an argument, never an environment variable,
//   never in a file. The buffer is overwritten as soon as the files are signed, and on every way out.
// - keytool and apksigner get a small environment of their own; their output is read here and never passed on, because a
//   Java error text is not ours to vouch for. The only thing printed about the key is the certificate's fingerprint.
// - The one temporary folder (.signing-<pid>-*, mode 0700, beside the output) holds copies of the APKs only. It is removed
//   on every way out, signals included; after a kill -9 or a power cut the next run removes it.
//
// ORDER: everything that can be refused without the password is refused before it is asked for.
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, openSync, readSync, closeSync, readdirSync, realpathSync, renameSync, rmSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { basename, dirname, join, resolve } from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { FINGERPRINT_FILE, SHIPPED_ABIS, UNIVERSAL, checkAndroidOpen, fileName, findBuildTool, readPublishedFingerprint } from './android-open-check.mjs';
import { readRecord, sha256File, sourceState } from './build-record.mjs';
import { VersionError, computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const ABIS = [UNIVERSAL, ...SHIPPED_ABIS];
const MAX_PASSWORD = 1024;
const PROMPT_ATTEMPTS = 3;
const USAGE = 'usage: sign-apk.sh <tag> --keystore FILE [--alias NAME] [--in DIR] [--out DIR] [--password-stdin]';

/** A refusal or a failure with a text that is safe to print. */
export class SignError extends Error {
  constructor(message, code = 1) {
    super(message);
    this.code = code;
  }
}
const refuse = (message, code) => {
  throw new SignError(message, code);
};
const colons = (hex) => hex.match(/../g).join(':').toUpperCase();
/** The release asset name (design D4). */
export const signedName = (version, abi) => `golpo-open-${version}-${abi}.apk`;

// ------------------------------------------------------------------------------------------------ arguments

export function parseArgs(argv) {
  const opts = { passwordStdin: false };
  const valued = { '--keystore': 'keystore', '--alias': 'alias', '--in': 'in', '--out': 'out' };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--password-stdin') opts.passwordStdin = true;
    else if (a in valued) {
      if (!argv[i + 1]) refuse(`${a} needs a value\n${USAGE}`, 2);
      opts[valued[a]] = argv[++i];
    } else if (a.startsWith('-')) {
      // the value is never repeated: it may be a password typed by mistake
      const option = a.split('=')[0];
      if (/pass/i.test(option)) refuse(`${option}: a password is never an argument (other programs can read arguments, and the shell keeps them in its history). If you typed the real password, change it. Leave the option out and type the password when asked.`, 2);
      refuse(`unknown option ${option}\n${USAGE}`, 2);
    } else if (opts.tag === undefined) opts.tag = a;
    else refuse(`one tag only (a second word was given)\n${USAGE}`, 2);
  }
  if (!opts.tag || !opts.keystore) refuse(USAGE, 2);
  return opts;
}

const path = (text) => resolve(text.startsWith('~/') ? join(homedir(), text.slice(2)) : text);

// ---------------------------------------------------------------------------- refusals that need no password

function publishedFingerprint(root) {
  const published = readPublishedFingerprint(root);
  if (published.state === 'absent' || published.state === 'empty') {
    refuse(`${FINGERPRINT_FILE} ${published.state === 'absent' ? 'does not exist' : 'is empty'}: publish the certificate's fingerprint there first (docs/releasing.md); nothing can be signed as a release without it`);
  }
  if (published.state !== 'ok') refuse(`${FINGERPRINT_FILE} does not hold a SHA-256 fingerprint (64 hex digits)`);
  const tracked = spawnSync('git', ['-C', root, 'ls-files', '--error-unmatch', FINGERPRINT_FILE], { stdio: 'ignore' }).status === 0;
  if (!tracked) refuse(`${FINGERPRINT_FILE} is not committed`);
  return published.fingerprint;
}

function recordOfThisSource({ root, dir, version }) {
  const { record, problem } = readRecord(dir);
  if (problem) refuse(`${problem}. Run make release-android-open TAG=v${version.name} first`);
  if (record.versionName !== version.name || String(record.versionCode) !== String(version.code)) {
    refuse(`the placeholder build is version ${record.versionName} (code ${record.versionCode}), not ${version.name} (code ${version.code})`);
  }
  if (!record.commit || record.clean !== true) refuse('the placeholder build was made from a source with uncommitted changes (or without a commit): build again from a clean checkout');
  const now = sourceState(root);
  if (now.commit !== record.commit) refuse(`the source is at commit ${now.commit}, the placeholder build was made from ${record.commit}: check out that commit, or build again`);
  if (!now.clean) refuse(`the source has uncommitted changes: ${now.changes.slice(0, 5).join(', ')}${now.changes.length > 5 ? ` and ${now.changes.length - 5} more` : ''}`);
  return record;
}

/** The keystore file itself: an encrypted PKCS12 file of this user, private, outside every git working tree. */
function checkKeystoreFile(file) {
  if (!existsSync(file) || !statSync(file).isFile()) refuse(`the keystore ${file} is not a file`);
  const real = realpathSync(file);
  const { mode, uid } = statSync(real);
  if (uid !== process.getuid()) refuse('the keystore belongs to another user');
  if (mode & 0o077) refuse(`the keystore can be read by others (mode ${(mode & 0o777).toString(8)}): chmod 600 it`);
  if (/test[ _.-]*only/i.test(basename(real))) refuse('the keystore is marked TEST ONLY; a release is never signed with it');
  if (spawnSync('git', ['-C', dirname(real), 'rev-parse', '--is-inside-work-tree'], { encoding: 'utf8' }).stdout.trim() === 'true') {
    refuse('the keystore lies inside a git working tree: keep it outside every repository');
  }
  const head = Buffer.alloc(4);
  const fd = openSync(real, 'r');
  readSync(fd, head, 0, 4, 0);
  closeSync(fd);
  const magic = head.toString('hex');
  if (magic === 'feedfeed' || magic === 'cececece') refuse('the keystore has the old JKS or JCEKS format, whose encryption is weak: convert it to PKCS12 (keytool -importkeystore -deststoretype PKCS12)');
  if (head[0] !== 0x30) refuse('the keystore is not a PKCS12 file');
  return real;
}

// -------------------------------------------------------------------------------------------- the password

/**
 * Reads one line of bytes into a fresh buffer that ends with a newline. With a `prompt` the input is a terminal: it goes
 * into raw mode (keys, no echo) BEFORE the prompt appears, so that not even the first key is shown.
 */
function readSecret(input, { prompt }) {
  const raw = prompt !== undefined;
  return new Promise((resolvePromise, reject) => {
    const typed = Buffer.alloc(MAX_PASSWORD);
    let length = 0;
    const finish = (error) => {
      input.off('data', onData);
      input.off('end', onEnd);
      if (raw) {
        input.setRawMode(false);
        process.stdout.write('\n');
      }
      input.pause();
      input.unref?.();
      if (error) {
        typed.fill(0);
        reject(error);
        return;
      }
      const secret = Buffer.alloc(length + 1);
      typed.copy(secret, 0, 0, length);
      secret[length] = 0x0a;
      typed.fill(0);
      resolvePromise(secret);
    };
    const onData = (chunk) => {
      for (const byte of chunk) {
        if (byte === 0x0a || byte === 0x0d) {
          chunk.fill(0);
          finish(length === 0 ? new SignError('no password was given') : null);
          return;
        }
        if (raw && (byte === 0x03 || byte === 0x04)) {
          chunk.fill(0);
          finish(new SignError('stopped at the password; nothing was signed', 130));
          return;
        }
        if (raw && (byte === 0x7f || byte === 0x08)) {
          // one character back: a UTF-8 character is its first byte and the 10xxxxxx bytes after it
          while (length > 0 && (typed[--length] & 0xc0) === 0x80);
        } else if (raw && byte === 0x15) length = 0; // ctrl-U: the whole line
        else if (length === MAX_PASSWORD) {
          chunk.fill(0);
          finish(new SignError(`the password is longer than ${MAX_PASSWORD} bytes`));
          return;
        } else typed[length++] = byte;
      }
      chunk.fill(0);
    };
    const onEnd = () => finish(length === 0 ? new SignError('no password was given') : null);
    input.on('data', onData);
    input.on('end', onEnd);
    if (raw) {
      input.setRawMode(true);
      process.stdout.write(prompt);
    }
    input.ref?.();
    input.resume();
  });
}

// ------------------------------------------------------------------------------------- keytool and apksigner

/** What the Java tools get to see of the environment: enough to find Java, nothing else. */
function toolEnv(tmp) {
  const env = { TMPDIR: tmp, LC_ALL: 'en_US.UTF-8' };
  for (const k of ['PATH', 'HOME', 'JAVA_HOME', 'ANDROID_HOME', 'ANDROID_SDK_ROOT']) if (process.env[k]) env[k] = process.env[k];
  return env;
}

/** Runs one tool with the secret on its standard input, in the private folder: { code, out, err }. Its output is never printed. */
function runTool(state, cmd, args, secret) {
  return new Promise((resolvePromise) => {
    const child = spawn(cmd, args, { cwd: state.tmp, env: toolEnv(state.tmp), stdio: ['pipe', 'pipe', 'pipe'] });
    state.child = child;
    let out = '';
    let err = '';
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (err += d));
    child.on('error', () => resolvePromise({ code: -1, out: '', err: '' }));
    child.on('close', (code) => {
      state.child = null;
      resolvePromise({ code: code ?? -1, out, err });
    });
    child.stdin.on('error', () => {}); // the tool may stop before it reads
    if (secret) child.stdin.write(secret);
    child.stdin.end();
  });
}

/** The key entries of `keytool -list -v` (English): [{ alias, owner, sha256 }], and the keystore type. */
export function parseKeytool(out) {
  const type = /^Keystore type: (\S+)/m.exec(out)?.[1] ?? null;
  const keys = out.split(/^Alias name: /m).slice(1).filter((e) => /^Entry type: PrivateKeyEntry/m.test(e)).map((e) => ({
    alias: e.split('\n')[0].trim(),
    owner: /^Owner: (.*)$/m.exec(e)?.[1] ?? '',
    sha256: /^\s*SHA256: ([0-9A-F:]+)\s*$/m.exec(e)?.[1].replaceAll(':', '').toLowerCase() ?? null,
  }));
  return { type, keys };
}

/** Opens the keystore: { type, keys }, or null when the password is wrong. */
async function openKeystore(state, keystore, secret) {
  const r = await runTool(state, 'keytool', ['-J-Duser.language=en', '-J-Duser.country=US', '-list', '-v', '-keystore', keystore], secret);
  if (r.code === 0) return parseKeytool(r.out); // (its own password prompt goes to stderr)
  if (/password was incorrect/i.test(r.out + r.err)) return null;
  return refuse('keytool cannot read the keystore (damaged, or not PKCS12)');
}

/** Picks the key and holds it against the published fingerprint and the marks of keys that must never sign a release. */
function chooseKey({ type, keys }, { alias, published, debugFingerprint }) {
  if (type !== 'PKCS12') refuse(`the keystore type is ${type}, not PKCS12`);
  if (keys.length === 0) refuse('the keystore holds no private key');
  if (alias === undefined && keys.length > 1) refuse(`the keystore holds ${keys.length} keys: name one with --alias`);
  const key = alias === undefined ? keys[0] : keys.find((k) => k.alias.toLowerCase() === alias.toLowerCase());
  if (!key) refuse('the keystore holds no private key under the given alias');
  if (!key.sha256) refuse('the certificate of the key could not be read');
  if (/CN=Android Debug\b/i.test(key.owner) || key.sha256 === debugFingerprint) refuse('this is the Android debug key; a release is never signed with it');
  if (/test[ _.-]*only/i.test(`${key.owner}\n${key.alias}`)) refuse('this key is marked TEST ONLY; a release is never signed with it');
  if (key.sha256 !== published) refuse(`the key's certificate is ${colons(key.sha256)}, the published one (${FINGERPRINT_FILE}) is ${colons(published)}: this is not the release key`);
  return key;
}

// ---------------------------------------------------------------------------------------- after the signing

/** name -> "size crc" of every entry of a zip. */
function contents(apk) {
  const out = spawnSync('unzip', ['-v', apk], { encoding: 'utf8', maxBuffer: 1 << 28 }).stdout ?? '';
  const map = new Map();
  for (const line of out.split('\n')) {
    const m = /^\s*(\d+)\s+\S+\s+\d+\s+-?\d+%\s+\S+\s+\S+\s+([0-9a-f]{8})\s{2}(.*)$/.exec(line);
    if (m) map.set(m[3], `${m[1]} ${m[2]}`);
  }
  return map;
}
// the files of the old JAR signature: signing may remove them, and nothing else
const isJarSignature = (name) => /^META-INF\/(MANIFEST\.MF|[^/]+\.(SF|RSA|DSA|EC))$/.test(name);

/** The signed file holds exactly what the checked placeholder holds. */
export function sameContents(before, after) {
  const [a, b] = [contents(before), contents(after)].map((m) => [...m].filter(([n]) => !isJarSignature(n)).map(([n, v]) => `${n} ${v}`).sort());
  return a.length > 0 && a.length === b.length && a.every((line, i) => line === b[i]);
}

/** Signature schemes v2 and v3 and one signer, no v1 (minimum SDK 26 never reads it): the problems, as text. */
function schemeProblems(apksigner, apk) {
  const out = spawnSync(apksigner, ['verify', '--verbose', apk], { encoding: 'utf8' }).stdout ?? '';
  const scheme = (v) => new RegExp(`^Verified using ${v} scheme .*: true$`, 'm').test(out);
  const problems = [];
  if (!scheme('v2') || !scheme('v3')) problems.push(`${basename(apk)}: not signed with the schemes v2 and v3`);
  if (scheme('v1')) problems.push(`${basename(apk)}: carries a v1 (JAR) signature`);
  if (!/^Number of signers: 1$/m.test(out)) problems.push(`${basename(apk)}: not signed by exactly one signer`);
  return problems;
}

// --------------------------------------------------------------------------------------------------- the run

/** Folders of runs that were killed outright. A folder names the process that made it. */
function removeLeftovers(parent) {
  if (!existsSync(parent)) return;
  for (const name of readdirSync(parent)) {
    const pid = Number(/^\.signing-(\d+)-/.exec(name)?.[1]);
    if (!pid) continue;
    try {
      process.kill(pid, 0);
    } catch (e) {
      if (e.code === 'ESRCH') rmSync(join(parent, name), { recursive: true, force: true });
    }
  }
}

/** Lets a signal that arrived during a synchronous check be handled before the next step. */
const signalPoint = async () => {
  for (let i = 0; i < 2; i++) await new Promise((r) => setImmediate(r));
};

async function sign(argv, state, say) {
  const opts = parseArgs(argv);
  const root = resolve(here, '../..');
  let version;
  try {
    version = computeVersion(opts.tag);
  } catch (e) {
    if (e instanceof VersionError) refuse(e.message, 2);
    throw e;
  }
  const input = path(opts.in ?? join(root, 'build/release/android-open'));
  const out = path(opts.out ?? join(root, 'build/release/android-open-signed', version.name));

  // everything that needs no password
  if (opts.passwordStdin ? process.stdin.isTTY : !process.stdin.isTTY) {
    refuse(opts.passwordStdin ? '--password-stdin on a terminal would show the password: leave the option out' : 'no terminal to ask for the password on (a calling script gives it with --password-stdin)', 2);
  }
  const apksigner = findBuildTool('apksigner');
  if (!apksigner) refuse('apksigner was not found in the Android build-tools (set ANDROID_HOME)');
  if (spawnSync('keytool', ['-help'], { stdio: 'ignore' }).status !== 0) refuse('keytool was not found: install the JDK the Android build uses');
  if (existsSync(out)) refuse(`${out} exists: signed files are never overwritten; remove the folder yourself if it is not wanted`);
  const published = publishedFingerprint(root);
  const record = recordOfThisSource({ root, dir: input, version });
  const keystore = checkKeystoreFile(path(opts.keystore));

  // private copies: what is checked is what is signed
  const parent = dirname(out);
  mkdirSync(parent, { recursive: true });
  removeLeftovers(parent);
  state.work = mkdtempSync(join(parent, `.signing-${process.pid}-`));
  state.tmp = join(state.work, 'tmp');
  const [unsignedDir, signedDir] = [join(state.work, 'in'), join(state.work, 'signed')];
  for (const d of [state.tmp, unsignedDir, signedDir]) mkdirSync(d);
  const files = ABIS.map((abi) => {
    const name = fileName(version.name, abi);
    if (!existsSync(join(input, name))) refuse(`${name} is missing in ${input}`);
    const copy = join(unsignedDir, name);
    copyFileSync(join(input, name), copy);
    if (sha256File(copy) !== record.files[name]) refuse(`${name} is not the file the build wrote (its SHA-256 differs from the build record): build again`);
    return { abi, copy, signed: join(signedDir, signedName(version.name, abi)) };
  });
  say(`version ${version.name}, version code ${version.code}, source commit ${record.commit}`);
  say('checking the four placeholder files');
  const before = checkAndroidOpen({ apks: files.map((f) => ({ abi: f.abi, file: f.copy })), version, root, mode: 'placeholder' });
  if (before.problems.length) refuse(`the placeholder build does not pass its check:\n  ${before.problems.join('\n  ')}`);
  const debugFingerprint = before.files[0].signature?.sha256;
  if (published === debugFingerprint) refuse(`${FINGERPRINT_FILE} holds the fingerprint of the Android debug key; a release is never signed with it`);
  await signalPoint();

  // from here on with the password
  let opened = null;
  for (let attempt = 1; !opened; attempt++) {
    state.secret = await readSecret(process.stdin, opts.passwordStdin ? {} : { prompt: 'Keystore password (nothing is shown while you type): ' });
    opened = await openKeystore(state, keystore, state.secret);
    if (!opened) {
      state.secret.fill(0);
      if (opts.passwordStdin || attempt === PROMPT_ATTEMPTS) refuse('the keystore password is wrong');
      say('the password is wrong, once more');
    }
  }
  const key = chooseKey(opened, { alias: opts.alias, published, debugFingerprint });
  say(`the key's certificate is the published one, SHA-256 ${colons(key.sha256)}`);
  for (const f of files) {
    const r = await runTool(state, apksigner, [
      'sign', '--ks', keystore, '--ks-type', 'PKCS12', '--ks-key-alias', key.alias, '--ks-pass', 'stdin',
      '--v1-signing-enabled', 'false', '--v2-signing-enabled', 'true', '--v3-signing-enabled', 'true', '--v4-signing-enabled', 'false',
      '--debuggable-apk-permitted', 'false', '--out', f.signed, f.copy,
    ], state.secret);
    if (r.code !== 0 || !existsSync(f.signed)) refuse(`apksigner could not sign ${basename(f.signed)} (exit ${r.code}); the key must have the same password as the keystore`);
    say(`signed ${basename(f.signed)}`);
  }
  state.secret.fill(0);

  say('checking the signed files (release mode)');
  const problems = files.flatMap((f) => [
    ...schemeProblems(apksigner, f.signed),
    ...(sameContents(f.copy, f.signed) ? [] : [`${basename(f.signed)}: its contents differ from the placeholder's`]),
  ]);
  const after = checkAndroidOpen({ apks: files.map((f) => ({ abi: f.abi, file: f.signed })), version, root, mode: 'release' });
  problems.push(...after.problems);
  if (problems.length || !after.publishable) refuse(`the signed files do not pass the release check:\n  ${problems.join('\n  ')}`);
  const source = sourceState(root);
  if (source.commit !== record.commit || !source.clean) refuse('the source changed while the files were being signed');
  await signalPoint();

  if (existsSync(out)) refuse(`${out} appeared during the run`);
  renameSync(signedDir, out);
  say(`PASS: four signed files in ${out}`);
  for (const f of after.files) process.stdout.write(`  ${f.file}\n    ${f.size} bytes  SHA-256 ${f.sha256}\n`);
}

async function main(argv) {
  const state = { work: null, tmp: null, child: null, secret: null };
  const say = (text) => process.stdout.write(`sign-apk: ${text}\n`);
  const cleanup = () => {
    state.secret?.fill(0);
    state.child?.kill('SIGKILL');
    if (state.work) rmSync(state.work, { recursive: true, force: true, maxRetries: 5, retryDelay: 50 });
    state.work = null;
  };
  process.on('exit', cleanup);
  for (const [signal, number] of [['SIGINT', 2], ['SIGTERM', 15], ['SIGHUP', 1]]) {
    process.on(signal, () => {
      cleanup();
      try {
        process.stderr.write(`sign-apk: stopped (${signal}); no signed file was left\n`);
      } finally {
        process.exit(128 + number);
      }
    });
  }
  try {
    await sign(argv, state, say);
    return 0;
  } catch (e) {
    // an unexpected error is named by its code only: its text could hold anything
    process.stderr.write(e instanceof SignError ? `sign-apk: ${e.message}\n` : `sign-apk: unexpected failure (${e?.code ?? e?.name ?? 'error'})\n`);
    if (state.work) process.stderr.write('sign-apk: no signed file was left\n');
    return e instanceof SignError ? e.code : 1;
  } finally {
    cleanup();
  }
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = await main(process.argv.slice(2));
