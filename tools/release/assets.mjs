// Release assets of the open Android edition (add-open-distribution task 2.6): their names, the `SHA256SUMS` file
// (made and checked) and the release notes. No dependency; runs on the owner's Mac.
//
// Names: `golpo-open-<version>-<abi>.apk`, the same four every release (universal and one per ABI).
//
// SHA256SUMS: one line per listed file, `<64 hex digits>  <name>` (two spaces, the text-mode format), sorted by name, so
// `shasum -a 256 -c SHA256SUMS` (macOS) and `sha256sum -c SHA256SUMS` (Linux) both work in the folder of the downloads.
// Listed: the four APKs and the IPA `golpo-open-<version>.ipa` (both required: the build step of make release-prepare makes
// them together, task 4.6), `provenance.json` and `golpo-release.pub` when present.
// Never listed: `SHA256SUMS` itself and the signature files (`SHA256SUMS.sig`, `provenance.json.sig`).
//
// PLACEHOLDER builds (debug-signed, named PLACEHOLDER-DEBUG-SIGNED-...) never get a real name, a SHA256SUMS or notes:
// making SHA256SUMS runs the release-mode APK check (the certificate of tools/release/signing-fingerprint.txt, which the
// owner creates with the key) and refuses unless it says `publishable`. The signing step
// (sign-apk.sh, task 2.5) writes the four APKs under these names into one folder; `stageAssets` copies and names others.
//
// CLI:
//   node assets.mjs sums  --dir DIR --version V [--root REPO]    check the four APKs, write DIR/SHA256SUMS
//   node assets.mjs check --dir DIR --version V                  the folder against its SHA256SUMS (what a user's tool says, plus more)
//   node assets.mjs notes --version V [--changes FILE] [--root REPO] [--out FILE]
//   Exit 0 / 1 (refused, problems printed) / 2 (usage).
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  FINGERPRINT_FILE, NOTE_NAME, PLACEHOLDER_PREFIX, SHIPPED_ABIS, UNIVERSAL, checkAndroidOpen, readPublishedFingerprint,
} from './android-open-check.mjs';
import { RELEASES_REPOSITORY } from './altstore.mjs';
import { PUBLIC_KEY_NAME, PUBLIC_KEY_URL, namespaceOf, verifyCommand } from './release-signature.mjs';
import { computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));

export const SUMS_NAME = 'SHA256SUMS';
/** Never listed in SHA256SUMS: itself and the detached signatures (they are made after it). */
export const UNLISTED = Object.freeze([SUMS_NAME, `${SUMS_NAME}.sig`, 'provenance.json.sig']);
/** Listed when present, besides the APKs and the IPA. */
export const OPTIONAL_LISTED = Object.freeze(['provenance.json', 'golpo-release.pub']);
export const ABIS = Object.freeze([UNIVERSAL, ...SHIPPED_ABIS]);
/** The install guide the notes point to (the readme of the releases repository holds the guides). */
export const GUIDE_URL = `https://github.com/${RELEASES_REPOSITORY}#readme`;

export class AssetError extends Error {
  constructor(problems) {
    const list = Array.isArray(problems) ? problems : [problems];
    super(list.join('\n'));
    this.problems = list;
  }
}
const refuse = (...problems) => {
  throw new AssetError(problems);
};

const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');
export const isPlaceholderName = (name) => basename(name).startsWith(PLACEHOLDER_PREFIX);

/** The version name (`1.4.0`, `1.5.0-rc.1`) or a refusal. */
export function checkedVersion(version) {
  if (typeof version !== 'string' || version.startsWith('v') || version.includes(PLACEHOLDER_PREFIX)) {
    refuse(`version ${JSON.stringify(version)}: give the version name without a "v" (for example 1.4.0)`);
  }
  try {
    return computeVersion(`v${version}`).name;
  } catch (error) {
    return refuse(`version ${JSON.stringify(version)}: ${error.message}`);
  }
}

/** `golpo-open-<version>-<abi>.apk`. Refuses an unknown ABI and a malformed version. */
export function assetName(version, abi) {
  const name = checkedVersion(version);
  if (!ABIS.includes(abi)) refuse(`ABI ${JSON.stringify(abi)}: must be one of ${ABIS.join(', ')}`);
  return `golpo-open-${name}-${abi}.apk`;
}

/** The four APK names of a release, universal first. */
export const apkNames = (version) => ABIS.map((abi) => assetName(version, abi));

/** `golpo-open-<version>.ipa`, the iOS edition's asset of the same release. */
export const ipaName = (version) => `golpo-open-${checkedVersion(version)}.ipa`;

const isLinkable = (name, version) => apkNames(version).includes(name) || name === ipaName(version) || OPTIONAL_LISTED.includes(name);

// ------------------------------------------------------------------------------------------------ SHA256SUMS

/** Parses SHA256SUMS text into [{ hash, name }]; refuses any line that `shasum -c` would not read the same way. */
export function parseSums(text) {
  const problems = [];
  const entries = [];
  const lines = text.split('\n');
  if (lines.at(-1) === '') lines.pop();
  lines.forEach((line, i) => {
    const m = /^([0-9a-f]{64})  ([^/\\\s][^/\\]*)$/.exec(line);
    if (!m) problems.push(`${SUMS_NAME} line ${i + 1}: not "<64 lowercase hex digits>  <file name>" (two spaces): ${JSON.stringify(line)}`);
    else entries.push({ hash: m[1], name: m[2] });
  });
  if (lines.length === 0) problems.push(`${SUMS_NAME} is empty`);
  const seen = new Set();
  for (const { name } of entries) {
    if (seen.has(name)) problems.push(`${SUMS_NAME} lists ${name} twice`);
    seen.add(name);
  }
  if (problems.length) refuse(...problems);
  return entries;
}

/** The files of `dir` that SHA256SUMS must list: everything except the unlisted ones. Subfolders are a refusal. */
function listFolder(dir) {
  if (!existsSync(dir) || !statSync(dir).isDirectory()) refuse(`${dir} is not a folder`);
  const names = readdirSync(dir).sort();
  const folders = names.filter((n) => statSync(join(dir, n)).isDirectory());
  if (folders.length) refuse(...folders.map((n) => `${n}: a folder among the release assets`));
  return names;
}

/** Refuses placeholder files by name and by the note a placeholder build leaves beside them. */
function refusePlaceholders(names) {
  const bad = names.filter((n) => isPlaceholderName(n) || n === NOTE_NAME);
  if (bad.length) {
    refuse(...bad.map((n) => `${n}: a PLACEHOLDER (debug-signed) build file; it can never be a release asset, never gets a real name and is never listed`));
  }
}

/**
 * Makes `dir`/SHA256SUMS for a release. Refuses unless the folder holds exactly the four APKs under their real names
 * (plus the optional listed files and signatures), none of them a placeholder, and the release-mode APK check says
 * `publishable` (every APK signed with the certificate of tools/release/signing-fingerprint.txt). `check` is the
 * APK check, replaceable in tests. Returns { text, entries }.
 */
export function generateChecksums({ dir, version, root, env = process.env, check = checkAndroidOpen }) {
  const name = checkedVersion(version);
  const names = listFolder(dir);
  refusePlaceholders(names);
  const wanted = [...apkNames(name), ipaName(name)];
  const problems = [];
  for (const w of wanted) if (!names.includes(w)) problems.push(`${w}: missing from ${dir}`);
  for (const n of names) {
    if (!UNLISTED.includes(n) && !isLinkable(n, name)) problems.push(`${n}: not a release asset of ${name} (unexpected file; rename it or take it out)`);
  }
  if (problems.length) refuse(...problems);
  const result = check({ apks: ABIS.map((abi) => ({ abi, file: join(dir, assetName(name, abi)) })), version: { name, code: String(computeVersion(`v${name}`).code) }, root, env, mode: 'release' });
  if (!result.publishable || result.problems.length) {
    refuse(...result.problems, `the release-mode APK check does not say publishable (is ${FINGERPRINT_FILE} there, and are the APKs signed with that certificate?)`);
  }
  const listed = names.filter((n) => !UNLISTED.includes(n));
  const entries = listed.map((n) => ({ name: n, hash: sha256(readFileSync(join(dir, n))) }));
  const text = entries.map((e) => `${e.hash}  ${e.name}\n`).join('');
  writeFileSync(join(dir, SUMS_NAME), text);
  return { text, entries };
}

/**
 * Checks `dir` against its SHA256SUMS and returns the list of problems (empty = fine). It reports a file that is
 * missing, not listed, renamed (a listed name gone and an unlisted file with the same hash) or changed, a placeholder
 * and a malformed line; the same four APKs must be listed. Never throws for a bad folder.
 */
export function checkChecksums({ dir, version }) {
  const problems = [];
  let name;
  try {
    name = checkedVersion(version);
  } catch (error) {
    return error.problems;
  }
  let names;
  try {
    names = listFolder(dir);
  } catch (error) {
    return error.problems;
  }
  if (!names.includes(SUMS_NAME)) return [`${SUMS_NAME}: missing from ${dir}`];
  let entries;
  try {
    entries = parseSums(readFileSync(join(dir, SUMS_NAME), 'utf8'));
  } catch (error) {
    return error.problems;
  }
  for (const n of [...names, ...entries.map((e) => e.name)]) {
    if (isPlaceholderName(n) || n === NOTE_NAME) problems.push(`${n}: a PLACEHOLDER (debug-signed) build file is never a release asset`);
  }
  const present = new Set(names);
  const listedNames = new Set(entries.map((e) => e.name));
  const hashOf = new Map();
  for (const n of names) if (!UNLISTED.includes(n)) hashOf.set(n, sha256(readFileSync(join(dir, n))));
  const unlisted = names.filter((n) => !UNLISTED.includes(n) && !listedNames.has(n));
  for (const e of entries) {
    if (!present.has(e.name)) {
      const twin = unlisted.find((n) => hashOf.get(n) === e.hash);
      problems.push(twin
        ? `${e.name}: listed in ${SUMS_NAME} but missing; ${twin} has the same content (renamed?)`
        : `${e.name}: listed in ${SUMS_NAME} but missing from ${dir}`);
    } else if (hashOf.get(e.name) !== e.hash) {
      problems.push(`${e.name}: changed (its SHA-256 is not the one in ${SUMS_NAME})`);
    }
  }
  for (const n of unlisted) problems.push(`${n}: in ${dir} but not listed in ${SUMS_NAME}`);
  for (const w of [...apkNames(name), ipaName(name)]) if (!listedNames.has(w)) problems.push(`${w}: not listed in ${SUMS_NAME} (every release lists the four APKs and the IPA)`);
  for (const e of entries) {
    if (UNLISTED.includes(e.name)) problems.push(`${e.name}: must not be listed in ${SUMS_NAME}`);
    else if (!isLinkable(e.name, name) && !isPlaceholderName(e.name)) problems.push(`${e.name}: not a release asset of ${name}`);
  }
  return [...new Set(problems)];
}

/**
 * Names the four signed APKs for release: copies `apks` ([{ abi, file }]) into `outDir` under their real names.
 * Refuses a placeholder (by file name or its note beside it) and anything but exactly the four ABIs. It does not sign
 * and does not decide that a file is really release-signed: `generateChecksums` does that with the APK check.
 */
export function stageAssets({ apks, version, outDir }) {
  const name = checkedVersion(version);
  const problems = [];
  for (const { file } of apks) {
    if (isPlaceholderName(file)) problems.push(`${basename(file)}: a PLACEHOLDER (debug-signed) build file cannot get a real asset name`);
    if (existsSync(join(dirname(file), NOTE_NAME))) problems.push(`${dirname(file)} holds ${NOTE_NAME}: a placeholder build folder cannot give release assets`);
  }
  const abis = apks.map((a) => a.abi).sort();
  if (JSON.stringify(abis) !== JSON.stringify([...ABIS].sort())) problems.push(`need exactly one APK for each of ${ABIS.join(', ')}; got ${abis.join(', ') || 'none'}`);
  if (problems.length) refuse(...new Set(problems));
  mkdirSync(outDir, { recursive: true });
  return apks.map(({ abi, file }) => {
    const target = join(outDir, assetName(name, abi));
    copyFileSync(file, target);
    return target;
  });
}

// ------------------------------------------------------------------------------------------- release notes

/** A change line may not read like a ticket or be a bare commit hash. */
const TICKET = /\b[A-Z]{2,5}-\d{2,5}\b/;
const BARE_HASH = /^[0-9a-f]{7,40}$/i;

const colons = (hex) => hex.match(/../g).join(':').toUpperCase();

/**
 * The release notes, in plain English. `changes` are user-visible change lines (the changelog, already worded for
 * people); none means "Maintenance release". Refuses without a published fingerprint (never prints an invented one),
 * with a placeholder version, and with a change line that holds a ticket number or is only a commit hash.
 * `approved` is the text the owner approved (release-notes.mjs); it stands as it is in the place of "What is new".
 */
export function releaseNotes({ version, changes = [], approved, root }) {
  const name = checkedVersion(version);
  const published = readPublishedFingerprint(root);
  if (published.state !== 'ok') {
    refuse(published.state === 'invalid'
      ? `${FINGERPRINT_FILE} does not hold a SHA-256 fingerprint: ${JSON.stringify(published.text)}`
      : `${FINGERPRINT_FILE} is ${published.state === 'absent' ? 'missing' : 'empty'}: the owner creates it with the release key; notes are never written with a made-up fingerprint`);
  }
  const lines = changes.map((c) => c.trim()).filter(Boolean);
  const bad = lines.filter((c) => TICKET.test(c) || BARE_HASH.test(c));
  if (bad.length) refuse(...bad.map((c) => `change line ${JSON.stringify(c)}: write it for people (no ticket numbers, not only a commit hash)`));
  const fingerprint = colons(published.fingerprint);
  const prerelease = computeVersion(`v${name}`).prerelease;
  const what = lines.length ? lines.map((c) => `- ${c.replace(/^[-*]\s+/, '')}`).join('\n') : 'Maintenance release. Nothing you will notice changed; this one keeps the app building and safe.';
  const pick = 'Most phones want `golpo-open-' + name + '-arm64-v8a.apk`. If you are not sure, take `golpo-open-' + name + '-universal.apk`, which works on every phone and is bigger.';
  return `# Golpo ${name}${prerelease ? ' (pre-release)' : ''}

${prerelease ? 'This is a test version. The Golpo app will not offer it as an update. Install it only if you want to try it early.\n\n' : ''}${approved === undefined ? `## What is new\n\n${what}` : approved.trim()}

## Which file do I download?

${pick}

## Check your download

Every file is listed in \`${SUMS_NAME}\` with its checksum. Download \`${SUMS_NAME}\` too and open a terminal in the folder that holds both. Say which file you downloaded (here the universal one; use your own file's name):

- on a Mac: \`grep golpo-open-${name}-universal.apk ${SUMS_NAME} | shasum -a 256 -c\`
- on Linux: \`grep golpo-open-${name}-universal.apk ${SUMS_NAME} | sha256sum -c\`

The line for your file must say \`OK\`. If it says \`FAILED\`, delete the download and do not install it.

To check that the list itself is ours, also download \`${SUMS_NAME}.sig\` and \`${PUBLIC_KEY_NAME}\`. First compare \`${PUBLIC_KEY_NAME}\` with the one in the source code: ${PUBLIC_KEY_URL}. They must be the same, or the next answer means nothing. Then, on a Mac or on Linux (it needs OpenSSH 8.1 or newer):

\`${verifyCommand(`v${name}`, SUMS_NAME)}\`

The answer must begin with \`Good "${namespaceOf(`v${name}`, SUMS_NAME)}" signature\`.

The app is signed with a certificate with this SHA-256 fingerprint:

\`${fingerprint}\`

Android shows the same value when you check the app's signing details (for example with \`apksigner verify --print-certs\`). If it differs, do not install it.

## Installing

Step-by-step guides: ${GUIDE_URL}
`;
}

// ------------------------------------------------------------------------------------------------------ CLI

function parseArgs(argv, allowed) {
  const opts = {};
  for (let i = 0; i < argv.length; i += 2) {
    if (!allowed.includes(argv[i]) || argv[i + 1] === undefined) return null;
    opts[argv[i].slice(2)] = argv[i + 1];
  }
  return opts;
}

export function main(argv) {
  const [command, ...rest] = argv;
  const usage = 'usage: assets.mjs sums --dir DIR --version V [--root REPO] | check --dir DIR --version V | notes --version V [--changes FILE] [--root REPO] [--out FILE]\n';
  const spec = { sums: ['--dir', '--version', '--root'], check: ['--dir', '--version'], notes: ['--version', '--changes', '--root', '--out'] }[command];
  const opts = spec && parseArgs(rest, spec);
  if (!opts || !opts.version || (command !== 'notes' && !opts.dir)) {
    process.stderr.write(usage);
    return 2;
  }
  const root = resolve(opts.root ?? join(here, '../..'));
  try {
    if (command === 'sums') {
      const { entries } = generateChecksums({ dir: resolve(opts.dir), version: opts.version, root });
      process.stdout.write(`wrote ${join(opts.dir, SUMS_NAME)} (${entries.length} files)\n`);
    } else if (command === 'check') {
      const problems = checkChecksums({ dir: resolve(opts.dir), version: opts.version });
      for (const p of problems) process.stdout.write(`  FAIL  ${p}\n`);
      if (problems.length) return 1;
      process.stdout.write(`  ok    ${opts.dir} matches ${SUMS_NAME}\n`);
    } else {
      const changes = opts.changes ? readFileSync(opts.changes, 'utf8').split('\n') : [];
      const text = releaseNotes({ version: opts.version, changes, root });
      if (opts.out) writeFileSync(opts.out, text);
      else process.stdout.write(text);
    }
    return 0;
  } catch (error) {
    if (!(error instanceof AssetError)) throw error;
    for (const p of error.problems) process.stderr.write(`  FAIL  ${p}\n`);
    return 1;
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
