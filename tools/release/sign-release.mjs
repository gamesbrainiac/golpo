// Signs SHA256SUMS and provenance.json with the owner's release signing key (add-open-distribution task 4.4, design D5).
// Start it through tools/release/sign-release.sh, which turns core dumps off; only the owner runs it, on the owner's Mac.
//
//   sign-release.sh <tag> --dir DIR --key FILE [--passphrase-stdin]
//     <tag>               v1.4.0 or v1.5.0-rc.1: a git tag on the checked-out commit
//     --dir DIR           the release folder: the signed APKs, the IPA, golpo-release.pub, provenance.json, SHA256SUMS
//     --key FILE          the owner's key: an ed25519 key in an ENCRYPTED PKCS#8 PEM file, readable by the owner only,
//                         outside every git working tree
//     --passphrase-stdin  the passphrase is the first line of standard input (for the tests and a calling script);
//                         without it the command asks on the terminal and shows nothing while typing
//   sign-release.sh public-key --key FILE [--passphrase-stdin]
//     prints the line for tools/release/golpo-release.pub and signs nothing. The line is all that goes to standard output,
//     so it can be sent into that file or compared with it; the question and the messages go to standard error
//   sign-release.sh new-key --key FILE --name NAME [--passphrase-stdin]
//     makes the key (once): asks for a new passphrase twice (from standard input: two lines), writes FILE encrypted and
//     readable by the owner only, opens it again as a check and names its public half. FILE must not exist; its folder
//     must be private and outside every git working tree. NAME is a remark in the file; a key named TEST ONLY never signs
//   Exit 0 signed and checked, 1 refused or failed (no signature and no new key file is left), 2 usage, 128+n stopped by signal n.
//
// HOW THE KEY AND THE PASSPHRASE TRAVEL
// - The passphrase goes from the terminal into one buffer of this process and no further: no other program is started
//   after it was asked for. It is overwritten as soon as the key is open.
// - The key file is read as it is, encrypted; Node's own crypto opens it in memory. The open key is never written
//   anywhere and is gone when the process ends, right after the two signatures.
// - Printed about the key: its public half and that half's fingerprint, nothing else.
// - There is no temporary file at all: the two signature files are the only thing written, after both were checked.
// - A new key is made and encrypted in memory, and only its encrypted form is written (release-key.mjs).
//
// ORDER: everything that can be refused without the passphrase is refused before it is asked for.
import { createPrivateKey } from 'node:crypto';
import { closeSync, existsSync, openSync, readFileSync, readSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkAndroidOpen } from './android-open-check.mjs';
import { ABIS, assetName } from './assets.mjs';
import { sourceState } from './build-record.mjs';
import { checkContents, sourceProblems } from './provenance.mjs';
import { writeNewKey } from './release-key.mjs';
import { PUBLIC_KEY_FILE, SIGNED_FILES, keyFingerprint, publicKeyLine, rawPublicKey, readPublishedKey, signFile, signatureName, signatureProblem } from './release-signature.mjs';
import { askNewSecret, checkNewSecretFile, checkSecretFile, checkSecretSource, isTracked, parseCommandLine, path, refuse, runSigningCommand, signalPoint, withSecret } from './signing-command.mjs';
import { VersionError, computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const MAX_KEY_FILE = 4096;
const PUBLIC_KEY_COMMAND = 'public-key';
const NEW_KEY_COMMAND = 'new-key';
const USAGE = `usage: sign-release.sh <tag> --dir DIR --key FILE [--passphrase-stdin]
       sign-release.sh ${PUBLIC_KEY_COMMAND} --key FILE [--passphrase-stdin]
       sign-release.sh ${NEW_KEY_COMMAND} --key FILE --name NAME [--passphrase-stdin]`;
/** For the commands whose standard output is the public line and nothing else. */
const tell = (text) => process.stderr.write(`sign-release: ${text}\n`);

/** Reads the key file, still encrypted: { bytes, testOnly }. Refuses a file that is not encrypted or of another format. */
export function readKeyFile(file) {
  const real = checkSecretFile(file, 'key file');
  const bytes = Buffer.alloc(MAX_KEY_FILE + 1);
  const fd = openSync(real, 'r');
  const length = readSync(fd, bytes, 0, bytes.length, 0);
  closeSync(fd);
  if (length > MAX_KEY_FILE) refuse(`the key file is longer than ${MAX_KEY_FILE} bytes: not a key`);
  const text = bytes.subarray(0, length).toString('latin1');
  const labels = [...text.matchAll(/^-----BEGIN ([A-Z0-9 ]+)-----\r?$/gm)].map((m) => m[1]);
  if (labels.length !== 1) refuse('the key file does not hold exactly one PEM key');
  if (labels[0] === 'PRIVATE KEY') refuse('the key file is NOT ENCRYPTED: whoever copies it has the key. Encrypt it (docs/releasing.md) and destroy this copy');
  if (labels[0] !== 'ENCRYPTED PRIVATE KEY') refuse('the key file is not an encrypted PKCS#8 file (docs/releasing.md says how to make one; an ssh-keygen key has another format)');
  return { bytes: bytes.subarray(0, length), testOnly: /test[ _.-]*only/i.test(text) };
}

/** Asks for the passphrase and opens the key; `what` names the key in the question. */
export async function openKey(state, bytes, { fromStdin, say, output, what = 'release signing key' }) {
  const key = await withSecret(state, {
    fromStdin, secret: 'passphrase', prompt: `Passphrase of the ${what} (nothing is shown while you type): `, wrong: 'the passphrase is wrong (or the key file is damaged)', say, output,
  }, (secret) => {
    try {
      return createPrivateKey({ key: bytes, format: 'pem', passphrase: secret.subarray(0, -1) });
    } catch {
      return null;
    }
  });
  state.secret.fill(0);
  if (key.asymmetricKeyType !== 'ed25519') refuse('the key is not an ed25519 key');
  return key;
}

/** Everything that needs no secret: { published, files } with the bytes to sign. */
function checkRelease({ root, dir, tag, say }) {
  const version = computeVersion(tag);
  const published = readPublishedKey(root);
  if (published.problem) refuse(published.problem);
  if (!isTracked(root, PUBLIC_KEY_FILE)) refuse(`${PUBLIC_KEY_FILE} is not committed`);
  for (const file of SIGNED_FILES) if (existsSync(join(dir, signatureName(file)))) refuse(`${signatureName(file)} exists in ${dir}: signatures are never overwritten; remove them yourself if they are not wanted`);
  const fail = (what, problems) => problems.length && refuse(`${what}:\n  ${problems.join('\n  ')}`);
  const files = SIGNED_FILES.map((file) => ({ file, data: existsSync(join(dir, file)) ? readFileSync(join(dir, file)) : refuse(`${file} is missing in ${dir}`) }));
  const { problems, provenance } = checkContents({ dir, tag, publicKeyText: published.text });
  fail('the release folder does not agree with itself', problems);
  const source = sourceState(root);
  if (source.commit !== provenance.commit) refuse(`the source is at commit ${source.commit}, the release was built from ${provenance.commit}: check out ${tag}`);
  if (!source.clean) refuse(`the source has uncommitted changes: ${source.changes.slice(0, 5).join(', ')}`);
  fail('the provenance does not agree with the source', sourceProblems(root, { ...provenance, ...provenance.builder }));
  say('checking the four APKs (release mode)');
  const apks = checkAndroidOpen({ apks: ABIS.map((abi) => ({ abi, file: join(dir, assetName(version.name, abi)) })), version, root, mode: 'release' });
  if (apks.problems.length || !apks.publishable) refuse(`the APKs do not pass the release check:\n  ${apks.problems.join('\n  ')}`);
  say(`${tag}, commit ${provenance.commit}, run ${provenance.run}`);
  for (const [name, hash] of Object.entries(provenance.assets)) process.stdout.write(`  ${hash}  ${name}\n`);
  return { published, files };
}

async function newKey(opts, state) {
  if (!/^[A-Za-z0-9 ]{1,60}$/.test(opts.name)) refuse('the name is 1 to 60 letters, digits and spaces', 2);
  checkSecretSource(opts.passphraseStdin, 'passphrase');
  const file = checkNewSecretFile(path(opts.key), 'key file');
  await askNewSecret(state, {
    fromStdin: opts.passphraseStdin, secret: 'passphrase', nothing: 'no key was made', output: process.stderr, say: tell,
    prompt: 'New passphrase for the release signing key (nothing is shown while you type): ', again: 'The same passphrase again: ',
  });
  const raw = writeNewKey({ file, name: opts.name, passphrase: state.secret.subarray(0, -1), created: () => state.written.push(file) });
  state.secret.fill(0);
  await signalPoint();
  state.written = [];
  tell(`made ${file}, encrypted. Its public half is ${keyFingerprint(raw)}`);
}

async function sign(argv, state, say) {
  const opts = parseCommandLine(argv, { valued: { '--dir': 'dir', '--key': 'key', '--name': 'name' }, required: ['tag', 'key'], secret: 'passphrase', usage: USAGE });
  const onlyPublicKey = opts.tag === PUBLIC_KEY_COMMAND;
  const makeKey = opts.tag === NEW_KEY_COMMAND;
  if ((opts.dir === undefined) !== (onlyPublicKey || makeKey) || (opts.name === undefined) === makeKey) refuse(USAGE, 2);
  if (makeKey) return newKey(opts, state);
  if (!onlyPublicKey) {
    try {
      computeVersion(opts.tag);
    } catch (e) {
      if (e instanceof VersionError) refuse(e.message, 2);
      throw e;
    }
  }
  const root = resolve(here, '../..');
  const dir = opts.dir && path(opts.dir);

  // everything that needs no passphrase
  checkSecretSource(opts.passphraseStdin, 'passphrase');
  const { bytes, testOnly } = readKeyFile(path(opts.key));
  if (testOnly && !onlyPublicKey) refuse('the key file is marked TEST ONLY; a release is never signed with it');
  const release = onlyPublicKey ? null : checkRelease({ root, dir, tag: opts.tag, say });
  if (release) say('all checks passed, now the key');
  await signalPoint();

  // from here on with the passphrase
  const privateKey = await openKey(state, bytes, { fromStdin: opts.passphraseStdin, say: onlyPublicKey ? tell : say, output: onlyPublicKey ? process.stderr : undefined });
  const raw = rawPublicKey(privateKey);
  if (onlyPublicKey) {
    tell(`the key opens; its public half is ${keyFingerprint(raw)}`);
    // with the mark of a TEST ONLY key its line never counts as published
    process.stdout.write(`${testOnly ? '# TEST ONLY: a release is never signed with this key\n' : ''}${publicKeyLine(raw)}`);
    return;
  }
  const { published, files } = release;
  if (!raw.equals(published.raw)) refuse(`the key is ${keyFingerprint(raw)}, the published one (${PUBLIC_KEY_FILE}) is ${keyFingerprint(published.raw)}: this is not the release signing key`);
  const signatures = files.map(({ file, data }) => {
    const text = signFile({ data, tag: opts.tag, file, privateKey });
    const problem = signatureProblem({ data, tag: opts.tag, file, text, raw: published.raw });
    if (problem) refuse(`the new signature does not verify: ${problem}`);
    if (!readFileSync(join(dir, file)).equals(data)) refuse(`${file} changed during the run`);
    return { target: join(dir, signatureName(file)), text };
  });
  for (const { target, text } of signatures) {
    const fd = openSync(target, 'wx');
    state.written.push(target); // from here on it is ours to remove
    writeFileSync(fd, text);
    closeSync(fd);
  }
  await signalPoint();
  state.written = [];
  say(`PASS: signed with ${keyFingerprint(raw)}, the published key`);
  for (const { target } of signatures) process.stdout.write(`  ${target}\n`);
}

function main(argv) {
  const state = { written: [], secret: null };
  return runSigningCommand({
    name: 'sign-release',
    nothingLeft: argv[0] === NEW_KEY_COMMAND ? 'no key file was left' : 'no signature was left',
    state,
    started: () => state.written.length > 0,
    cleanup: () => {
      for (const file of state.written) rmSync(file, { force: true });
      state.written = [];
    },
    run: (say) => sign(argv, state, say),
  });
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = await main(process.argv.slice(2));
