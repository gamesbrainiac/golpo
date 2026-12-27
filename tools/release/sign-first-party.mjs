// Signs Golpo's own plugins with the owner's first-party plugin key (add-reference-plugins task 2.11, design D5). Start it
// through `make sign-first-party` or tools/release/sign-first-party.sh, which turns core dumps off. Only the owner runs it
// with a real key; anybody else runs it only with the TEST ONLY key and DRY_RUN=1.
//
//   make sign-first-party KEY=FILE [DRY_RUN=1]      (= sign-first-party.sh sign; the Makefile hands both over in the environment)
//     builds the plugins, signs each, checks each against the public key in the app, and puts them into build/first-party/,
//     from where `make bundle-plugins RELEASE=1` takes them. A dry run does the same in a new temporary folder.
//   sign-first-party.sh new-key --key FILE          makes the key (once), encrypted; FILE must not exist
//   sign-first-party.sh app-key --key FILE          prints the text of first_party_keys.json with the public half, signs nothing
//   sign-first-party.sh revocations --key FILE      signs the revocation list of the app again, in its place
//   Each takes --passphrase-stdin (for the tests and a calling script): the passphrase is the first line of standard input.
//   Exit 0 done, 1 refused or failed (nothing is changed), 2 usage, 128+n stopped by signal n.
//
// THE KEY is an ed25519 key in an ENCRYPTED PKCS#8 PEM file, as the release signing key is, and the same code reads it.
// - Everything that starts another program (the build of the plugins) is over BEFORE the passphrase is asked for. After that
//   this one process does everything, so neither the key nor the passphrase can reach an argument, an environment or a
//   child process, and nothing of either is written to a file.
// - The passphrase is overwritten as soon as the key is open. The open key is gone when the process ends, a moment later.
// - Printed about the key: its public half, nothing else.
//
// THE TEST ONLY KEY is public (keys.json of the package fixtures). A dry run takes that file as KEY, with no passphrase.
import { sign as cryptoSign } from 'node:crypto';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { APP_KEYS_FILE, PackagesError, TEST_KEYS_FILE, TEST_KEY_LABEL, appHoldsTestKey, appKeyIds, appKeysText, isTestKeyId, loadSdk, signedProblems, testKeys } from './first-party-packages.mjs';
import { writeNewKey } from './release-key.mjs';
import { rawPublicKey } from './release-signature.mjs';
import { openKey, readKeyFile } from './sign-release.mjs';
import { askNewSecret, checkNewSecretFile, checkSecretSource, parseCommandLine, path, refuse, runSigningCommand, signalPoint } from './signing-command.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const WHAT = 'first-party plugin key';
const GUIDE = 'docs/first-party-key.md';
const REVOKED_FILE = 'packages/golpo_plugin_host/assets/trust/revoked.json';
const OUT = 'build/first-party';
/** A development-only plugin that the owner's key must never vouch for, whatever the bundler lists. */
const NEVER = 'org.golpo.mockstore';
const COMMANDS = ['sign', 'new-key', 'app-key', 'revocations'];
const USAGE = `usage: make sign-first-party KEY=FILE [DRY_RUN=1]
       tools/release/sign-first-party.sh new-key|app-key|revocations --key FILE [--passphrase-stdin]`;
/** The remark that the file of the key begins with. */
const REMARK = 'Golpo first-party plugin key';

const tell = (text) => process.stderr.write(`sign-first-party: ${text}\n`);
const keyIdOf = (privateKey) => `ed25519:${rawPublicKey(privateKey).toString('base64url')}`;

/** Refuses a key that the app does not hold. */
function checkIsAppKey(keyId) {
  if (!appKeyIds(root).includes(keyId)) refuse(`this is not the key in the app: its public half is ${keyId}, the app holds ${appKeyIds(root).join(' and ')} (${APP_KEYS_FILE}); ${GUIDE} says how to put yours in`);
}

/** The owner's key file, still encrypted, after every refusal that needs no passphrase. */
function readOwnerKey(opts, { dryRun = false } = {}) {
  const file = path(opts.key);
  if (existsSync(file) && realpathSync(file) === realpathSync(join(root, TEST_KEYS_FILE))) refuse('this is the TEST ONLY key, which everybody has: it signs only in a practice run (make sign-first-party with DRY_RUN=1)');
  const { bytes, testOnly } = readKeyFile(file);
  if (testOnly && !dryRun) refuse('the key file is marked TEST ONLY: it signs only in a practice run (make sign-first-party with DRY_RUN=1)');
  checkSecretSource(opts.passphraseStdin, 'passphrase');
  return bytes;
}

/** Asks for the passphrase and opens the key: { privateKey, keyId }. */
async function openOwnerKey(state, bytes, opts, { dryRun = false } = {}) {
  await signalPoint();
  const privateKey = await openKey(state, bytes, { fromStdin: opts.passphraseStdin, say: tell, output: process.stderr, what: WHAT });
  const keyId = keyIdOf(privateKey);
  if (isTestKeyId(root, keyId) && !dryRun) refuse('this is the TEST ONLY key, which everybody has: it signs only in a practice run (make sign-first-party with DRY_RUN=1)');
  return { privateKey, keyId };
}

// ------------------------------------------------------------------------------------------------------ the plugins

/** Builds the plugins without a signature into `dir`; returns the bundler's lines about plugins it left out. */
function buildUnsigned(dir, say) {
  say('building the plugins');
  const env = { GOLPO_BUNDLE_OUT_DIR: dir };
  for (const name of ['PATH', 'HOME', 'TMPDIR']) if (process.env[name] !== undefined) env[name] = process.env[name];
  const r = spawnSync(join(root, 'tools/bundle-plugins.sh'), ['--for-signing'], { cwd: root, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 64 * 1024 * 1024 });
  if (r.status !== 0) refuse(`the plugins could not be built; the last lines were:\n  ${`${r.stdout ?? ''}${r.stderr ?? ''}`.trim().split('\n').slice(-6).join('\n  ')}`);
  return r.stderr.split('\n').flatMap((line) => /^bundle-plugins: (left out: .*)$/.exec(line)?.[1] ?? []);
}

async function signPlugins(opts, state, say) {
  const { dryRun } = opts;
  const file = path(opts.key);
  const practiceKey = dryRun && existsSync(file) && realpathSync(file) === realpathSync(join(root, TEST_KEYS_FILE));
  const bytes = practiceKey ? null : readOwnerKey(opts, { dryRun });
  if (!practiceKey && appHoldsTestKey(root)) refuse(`the app still holds the TEST ONLY key: put the public half of your key into it first (${GUIDE}, "Put the public half into the app")`);
  if (practiceKey) checkIsAppKey(testKeys(root).find((k) => k.label === TEST_KEY_LABEL).keyId);
  const sdk = await loadSdk(root);

  // everything that starts another program
  state.work = mkdtempSync(join(tmpdir(), 'golpo-sign-first-party-'));
  const freshDir = join(state.work, 'unsigned');
  const signedDir = join(state.work, 'signed');
  mkdirSync(freshDir);
  mkdirSync(signedDir);
  const leftOut = buildUnsigned(freshDir, say);
  const index = JSON.parse(readFileSync(join(freshDir, 'index.json'), 'utf8'));
  if (index.plugins.length === 0) refuse('every plugin was left out, so there is nothing to sign');
  if (index.plugins.some((p) => p.id === NEVER)) refuse('the development-only mock store plugin is among the plugins; it is never signed');

  // from here on with the key, and with no other program
  let key;
  if (practiceKey) key = sdk.signingKeyFromBytes(Buffer.from(testKeys(root).find((k) => k.label === TEST_KEY_LABEL).seedHex));
  else {
    const { privateKey, keyId } = await openOwnerKey(state, bytes, opts, { dryRun });
    key = { keyId, publicKey: keyId.slice('ed25519:'.length), sign: (message) => new Uint8Array(cryptoSign(null, message, privateKey)) };
  }
  checkIsAppKey(key.keyId);
  const testKey = isTestKeyId(root, key.keyId);
  const entryOf = (entry) => ({ ...entry, placeholder: entry.placeholder || testKey });
  for (const { id } of index.plugins) {
    const target = join(signedDir, `${id}.golpo`);
    writeFileSync(target, readFileSync(join(freshDir, `${id}.golpo`)));
    sdk.signArchive({ target, key });
    chmodSync(target, 0o644);
  }
  writeFileSync(join(signedDir, 'index.json'), `${JSON.stringify({ ...index, plugins: index.plugins.map(entryOf) }, null, 2)}\n`);
  chmodSync(join(signedDir, 'index.json'), 0o644);
  chmodSync(signedDir, 0o755);
  const problems = signedProblems({ sdk, root, freshDir, signedDir, entryOf });
  if (problems.length) refuse(`the signed plugins do not pass the check:\n  ${problems.join('\n  ')}`);
  await signalPoint();

  let out;
  if (dryRun) {
    out = signedDir;
    rmSync(freshDir, { recursive: true });
    state.work = null; // what is left is the result
  } else {
    out = join(root, OUT);
    mkdirSync(dirname(out), { recursive: true });
    // copied beside its place first (the temp folder can be on another disk), then swapped
    state.staged = mkdtempSync(join(dirname(out), '.first-party-'));
    for (const name of [...index.plugins.map((p) => `${p.id}.golpo`), 'index.json']) {
      writeFileSync(join(state.staged, name), readFileSync(join(signedDir, name)));
      chmodSync(join(state.staged, name), 0o644); // public files; the umask of the wrapper is for the key's sake
    }
    chmodSync(state.staged, 0o755);
    rmSync(out, { recursive: true, force: true });
    renameSync(state.staged, out);
    state.staged = null;
  }
  say(`${dryRun ? 'PRACTICE RUN, nothing in the project was changed. S' : 'PASS: s'}igned with ${key.keyId}${testKey ? ' (TEST ONLY)' : ', the key in the app'}`);
  for (const { id, version } of index.plugins) process.stdout.write(`  signed: ${id} ${version}\n`);
  for (const line of leftOut) process.stdout.write(`  ${line}\n`);
  for (const p of index.plugins.filter((e) => e.placeholder)) process.stdout.write(`  note: a finished app does not offer ${p.id} yet: its contact address is still a placeholder\n`);
  say(`the files are in ${out}`);
  if (!dryRun) say('next: make bundle-plugins RELEASE=1');
}

// --------------------------------------------------------------------------------------------------- the other commands

async function newKey(opts, state) {
  checkSecretSource(opts.passphraseStdin, 'passphrase');
  const file = checkNewSecretFile(path(opts.key), 'key file');
  await askNewSecret(state, {
    fromStdin: opts.passphraseStdin, secret: 'passphrase', nothing: 'no key was made', say: tell, output: opts.passphraseStdin ? undefined : process.stderr,
    prompt: opts.passphraseStdin ? undefined : `New passphrase for the ${WHAT} (nothing is shown while you type): `, again: opts.passphraseStdin ? undefined : 'The same passphrase again: ',
  });
  const raw = writeNewKey({ file, name: 'Golpo', what: REMARK, passphrase: state.secret.subarray(0, -1), created: () => { state.newKey = file; } });
  state.secret.fill(0);
  await signalPoint();
  state.newKey = null;
  tell(`made ${file}, encrypted. Its public half is ed25519:${raw.toString('base64url')}`);
}

async function printAppKey(opts, state) {
  const { keyId } = await openOwnerKey(state, readOwnerKey(opts), opts);
  tell(`the key opens; its public half is ${keyId}`);
  process.stdout.write(appKeysText(keyId));
}

async function signRevocations(opts, state) {
  const bytes = readOwnerKey(opts);
  if (appHoldsTestKey(root)) refuse(`the app still holds the TEST ONLY key: put the public half of your key into it first (${GUIDE}, "Put the public half into the app")`);
  const sdk = await loadSdk(root);
  const file = join(root, REVOKED_FILE);
  const { list } = sdk.parseStrictJson(readFileSync(file), { maxBytes: 1024 * 1024, maxDepth: 8 });
  if (list?.type !== 'golpo-revocation-list') refuse(`${REVOKED_FILE} does not hold a revocation list`);
  const { privateKey, keyId } = await openOwnerKey(state, bytes, opts);
  checkIsAppKey(keyId);
  // the format of RevocationList.encode and messageToSign (packages/golpo_plugin_host/lib/src/trust/revocation_list.dart)
  const message = Buffer.concat([Buffer.from('golpo-revocation-list-v1\n'), sdk.canonicalJson(list)]);
  const sig = cryptoSign(null, message, privateKey).toString('base64url');
  const next = `${file}.new`;
  state.staged = next;
  writeFileSync(next, `${JSON.stringify({ list, keyId, alg: 'ed25519', sig }, null, 2)}\n`);
  chmodSync(next, statSync(file).mode & 0o777);
  renameSync(next, file);
  state.staged = null;
  tell(`PASS: signed the revocation list (sequence ${list.sequence}) with ${keyId}, the key in the app`);
}

async function run(argv, state, say) {
  // `sign` takes KEY and DRY_RUN from the Makefile through the environment, so that no shell ever reads them
  const fromMake = argv[0] === 'sign';
  if (fromMake && !argv.includes('--key')) {
    if (!process.env.GOLPO_SIGN_KEY) refuse('no key file was named: make sign-first-party KEY=<file> (docs/first-party-key.md)', 2);
    argv = [...argv, '--key', process.env.GOLPO_SIGN_KEY];
  }
  const opts = parseCommandLine(argv, { valued: { '--key': 'key' }, required: ['tag', 'key'], secret: 'passphrase', usage: USAGE });
  if (!COMMANDS.includes(opts.tag)) refuse(USAGE, 2);
  if (fromMake) {
    const flag = process.env.GOLPO_SIGN_DRY_RUN ?? '';
    if (flag !== '' && flag !== '1') refuse('DRY_RUN must be 1 or left out', 2);
    opts.dryRun = flag === '1';
  }
  try {
    await { sign: signPlugins, 'new-key': newKey, 'app-key': printAppKey, revocations: signRevocations }[opts.tag](opts, state, say);
  } catch (e) {
    if (e instanceof PackagesError) refuse(e.message);
    throw e;
  }
}

const state = { secret: null, work: null, staged: null, newKey: null };
const argv = process.argv.slice(2);
process.exitCode = await runSigningCommand({
  name: 'sign-first-party',
  nothingLeft: argv[0] === 'new-key' ? 'no key file was left' : 'nothing in the project was changed',
  state,
  started: () => Boolean(state.work || state.staged || state.newKey),
  cleanup: () => {
    for (const what of [state.work, state.staged, state.newKey]) if (what) rmSync(what, { recursive: true, force: true });
    Object.assign(state, { work: null, staged: null, newKey: null });
  },
  run: (say) => run(argv, state, say),
});
