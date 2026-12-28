// provenance.json (add-open-distribution task 4.4, design D5): which commit, tag, release run and tools a release was made
// from, and the SHA-256 of every asset. Signed together with SHA256SUMS by tools/release/sign-release.sh.
//
//   node provenance.mjs write  --dir DIR --tag TAG [--identity FILE]     DIR: the folder of the signed APKs (and the IPA)
//       copies golpo-release.pub into DIR and writes DIR/provenance.json; then make SHA256SUMS (assets.mjs sums), then sign
//   node provenance.mjs verify --dir DIR --tag TAG [--public-key FILE]   the whole release folder: signatures, checksums, provenance
//   Exit 0 / 1 (refused or not genuine, problems printed) / 2 (usage).
//
// The file is deterministic: no time of writing, fixed key order, one way to print it, and a reader refuses any other text.
// It cannot say more than intended: every value is a version number, a hash, a tag, a run id or a name of a fixed list, so
// no user, host or home path fits in.
//
// THE INPUT, BUILD-IDENTITY.json, is written by the `build` step of make release-prepare (task 4.6) into
// build/release/<version>/. Exactly these keys:
//   { "format": 1,
//     "tag": "v1.4.0",
//     "commit": "<40 hex digits, the commit that was built>",
//     "run": "20270115T093000Z-1a2b3c4d",          the release run: its UTC start and 8 random hex digits
//     "toolchain": { "flutter": "3.50.2", ... },   the versions the tools REPORTED, one for each name of TOOLCHAIN
//     "pinFiles": { ".fvmrc": "<sha-256>", ... } } one for each name of PIN_FILES
// The tag must be a git tag on that commit, the pin files must have these hashes in that commit, and a tool that
// tools/versions.env of that commit pins must have that version.
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync, realpathSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { SUMS_NAME, UNLISTED, apkNames, checkChecksums, ipaName, isPlaceholderName, parseSums } from './assets.mjs';
import { PROVENANCE_NAME, PUBLIC_KEY_FILE, PUBLIC_KEY_NAME, SIGNED_FILES, keyFingerprint, parsePublicKey, readPublishedKey, signatureName, signatureProblem } from './release-signature.mjs';
import { computeVersion } from './version.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const PROVENANCE_FORMAT = 1;
export const IDENTITY_NAME = 'BUILD-IDENTITY.json';
/** The tools of a release build and their pin in tools/versions.env (null: the repository pins no version). */
export const TOOLCHAIN = Object.freeze({ flutter: 'FLUTTER_VERSION', dart: 'DART_VERSION', node: 'NODE_VERSION', jdk: 'JDK_VERSION', androidBuildTools: 'ANDROID_BUILD_TOOLS', xcode: null });
/** The files that pin the tools and the packages. */
export const PIN_FILES = Object.freeze(['.fvmrc', '.tool-versions', 'app/android/gradle/wrapper/gradle-wrapper.properties', 'app/android/settings.gradle.kts', 'pubspec.lock', 'tools/versions.env']);

export class ProvenanceError extends Error {
  constructor(problems) {
    const list = [problems].flat();
    super(list.join('\n'));
    this.problems = list;
  }
}
const refuse = (problems) => {
  throw new ProvenanceError(problems);
};
const sha256 = (data) => createHash('sha256').update(data).digest('hex');
const isObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

// ---------------------------------------------------------------------------------------------- the format

const HEX = /^[0-9a-f]{64}$/;
const COMMIT = /^[0-9a-f]{40}$/;
const RUN = /^\d{8}T\d{6}Z-[0-9a-f]{8}$/;
const TOOL_VERSION = /^\d{1,9}(\.\d{1,9}){0,3}$/;

/** Problems of an object that must have exactly `keys`, each a string that matches `pattern`. A bad value is not repeated. */
function mapProblems(what, value, keys, pattern) {
  if (!isObject(value)) return [`${what}: missing or not an object`];
  return [
    ...keys.filter((k) => !Object.hasOwn(value, k)).map((k) => `${what}: ${k} is missing`),
    ...Object.keys(value).flatMap((k, i) => {
      if (!keys.includes(k)) return [`${what}: entry ${i + 1} has a name that does not belong there`];
      return typeof value[k] === 'string' && pattern.test(value[k]) ? [] : [`${what}: the value of ${k} is malformed`];
    }),
  ];
}

const tagProblems = (tag) => {
  try {
    computeVersion(tag);
    return [];
  } catch {
    return ['tag: not a release tag'];
  }
};

/** The problems both files can have in what they share. */
const originProblems = (o, builder) => [
  ...(o.format === PROVENANCE_FORMAT ? [] : [`format: not ${PROVENANCE_FORMAT}`]),
  ...tagProblems(o.tag),
  ...(typeof o.commit === 'string' && COMMIT.test(o.commit) ? [] : ['commit: not 40 lowercase hex digits']),
  ...(typeof o.run === 'string' && RUN.test(o.run) ? [] : ['run: not <YYYYMMDD>T<HHMMSS>Z-<8 hex digits>']),
  ...mapProblems('toolchain', builder?.toolchain, Object.keys(TOOLCHAIN), TOOL_VERSION),
  ...mapProblems('pinFiles', builder?.pinFiles, PIN_FILES, HEX),
];
const extraKeys = (o, keys) => (Object.keys(o).every((k) => keys.includes(k)) ? [] : ['it holds a key that does not belong there']);
const parseObject = (text) => {
  try {
    const value = JSON.parse(text);
    return isObject(value) ? value : null;
  } catch {
    return null;
  }
};

/** Parses BUILD-IDENTITY.json; refuses anything but the format above. */
export function parseIdentity(text) {
  const o = parseObject(text);
  if (!o) refuse(`${IDENTITY_NAME} is not a JSON object`);
  const problems = [...extraKeys(o, ['format', 'tag', 'commit', 'run', 'toolchain', 'pinFiles']), ...originProblems(o, o)];
  if (problems.length) refuse(problems.map((p) => `${IDENTITY_NAME}: ${p}`));
  return o;
}

/** Every public file the provenance names: all but itself, SHA256SUMS (which lists it) and the signatures. */
const assetNames = (tag) => {
  const { name } = computeVersion(tag);
  return { required: [...apkNames(name), ipaName(name), PUBLIC_KEY_NAME], allowed: [...apkNames(name), ipaName(name), PUBLIC_KEY_NAME] };
};

/** The one text of a provenance: `origin` is an identity or a parsed provenance's facts, `assets` maps a name to its SHA-256. */
export function provenanceText({ tag, commit, run, toolchain, pinFiles }, assets) {
  const pick = (keys, from) => Object.fromEntries(keys.map((k) => [k, from[k]]));
  return `${JSON.stringify({
    format: PROVENANCE_FORMAT,
    tag,
    commit,
    run,
    builder: { toolchain: pick(Object.keys(TOOLCHAIN), toolchain), pinFiles: pick(PIN_FILES, pinFiles) },
    assets: pick(Object.keys(assets).sort(), assets),
  }, null, 2)}\n`;
}

/** Parses provenance.json; refuses anything that provenanceText would not have written. */
export function parseProvenance(text) {
  const o = parseObject(text);
  if (!o) refuse(`${PROVENANCE_NAME} is not a JSON object`);
  const problems = originProblems(o, o.builder);
  if (!isObject(o.assets)) problems.push('assets: missing or not an object');
  else if (tagProblems(o.tag).length === 0) {
    const { required, allowed } = assetNames(o.tag);
    problems.push(...mapProblems('assets', o.assets, allowed, HEX).filter((p) => required.some((n) => p.includes(n)) || !p.endsWith('is missing')));
  }
  if (problems.length === 0 && provenanceText({ ...o, ...o.builder }, o.assets) !== text) problems.push('not written the one way it is written (an extra or doubled key, another order or spacing)');
  if (problems.length) refuse(problems.map((p) => `${PROVENANCE_NAME}: ${p}`));
  return o;
}

// ----------------------------------------------------------------------------------- against the repository

const git = (root, args) => spawnSync('git', ['-C', root, ...args], { maxBuffer: 1 << 28 });

/** What `origin` ({ tag, commit, toolchain, pinFiles }) says against the repository: tag, pin files, pinned versions. */
export function sourceProblems(root, { tag, commit, toolchain, pinFiles }) {
  const tagged = git(root, ['rev-parse', '--verify', '--quiet', `refs/tags/${tag}^{commit}`]).stdout.toString().trim();
  if (!tagged) return [`the repository has no tag ${tag}`];
  if (tagged !== commit) return [`the tag ${tag} is commit ${tagged}, the build was made from ${commit}`];
  const problems = [];
  const committed = (file) => {
    const r = git(root, ['cat-file', 'blob', `${commit}:${file}`]);
    return r.status === 0 ? r.stdout : null;
  };
  for (const file of PIN_FILES) {
    const bytes = committed(file);
    if (!bytes) problems.push(`${file}: not in commit ${commit}`);
    else if (sha256(bytes) !== pinFiles[file]) problems.push(`${file}: its hash is not the one of commit ${commit}`);
  }
  const pins = committed('tools/versions.env')?.toString() ?? '';
  for (const [tool, name] of Object.entries(TOOLCHAIN)) {
    if (name === null) continue;
    const pin = new RegExp(`^${name}=(\\S+)$`, 'm').exec(pins)?.[1];
    if (!pin) problems.push(`tools/versions.env pins no ${name}`);
    // (the JDK is pinned by its major version)
    else if (toolchain[tool] !== pin && !(tool === 'jdk' && toolchain[tool].startsWith(`${pin}.`))) problems.push(`${tool} was ${toolchain[tool]}, the pin is ${pin}`);
  }
  return problems;
}

// ----------------------------------------------------------------------------------------- write and verify

/** Copies the published key into `dir` and writes `dir`/provenance.json from the identity and the files. Returns its text. */
export function writeProvenance({ dir, tag, root, identityFile }) {
  if (tagProblems(tag).length) refuse(`${JSON.stringify(tag)} is not a release tag (v1.4.0 or v1.5.0-rc.1)`);
  const published = readPublishedKey(root);
  if (published.problem) refuse(published.problem);
  if (!existsSync(identityFile)) refuse(`${identityFile} does not exist: the build step writes it (make release-prepare)`);
  const identity = parseIdentity(readFileSync(identityFile, 'utf8'));
  if (identity.tag !== tag) refuse(`${IDENTITY_NAME} is of ${identity.tag}, not of ${tag}`);
  const problems = sourceProblems(root, identity);
  if (!existsSync(dir)) refuse(`${dir} does not exist`);
  const names = readdirSync(dir);
  const { required, allowed } = assetNames(tag);
  for (const n of names) {
    if (UNLISTED.includes(n)) problems.push(`${n} is already there: the provenance comes before ${SUMS_NAME} and the signatures; take it out to start again`);
    else if (isPlaceholderName(n)) problems.push(`${n}: a PLACEHOLDER (debug-signed) build file is never a release asset`);
    else if (!allowed.includes(n) && n !== PROVENANCE_NAME) problems.push(`${n}: not a release asset of ${tag}`);
  }
  for (const n of required) if (!names.includes(n) && n !== PUBLIC_KEY_NAME) problems.push(`${n}: missing from ${dir}`);
  if (problems.length) refuse(problems);
  writeFileSync(join(dir, PUBLIC_KEY_NAME), published.text);
  const listed = [...new Set([...names, PUBLIC_KEY_NAME])].filter((n) => allowed.includes(n));
  const text = provenanceText(identity, Object.fromEntries(listed.map((n) => [n, sha256(readFileSync(join(dir, n)))])));
  parseProvenance(text);
  writeFileSync(join(dir, PROVENANCE_NAME), text);
  return text;
}

/**
 * The folder without its signatures: SHA256SUMS against the files, the provenance against SHA256SUMS, the key copy
 * against the published key. Returns { problems, provenance }.
 */
export function checkContents({ dir, tag, publicKeyText }) {
  if (tagProblems(tag).length) return { problems: [`${JSON.stringify(tag)} is not a release tag (v1.4.0 or v1.5.0-rc.1)`] };
  const problems = checkChecksums({ dir, version: computeVersion(tag).name });
  if (problems.length) return { problems };
  const listed = new Map(parseSums(readFileSync(join(dir, SUMS_NAME), 'utf8')).map((e) => [e.name, e.hash]));
  for (const n of [PROVENANCE_NAME, PUBLIC_KEY_NAME]) if (!listed.has(n)) problems.push(`${n}: not listed in ${SUMS_NAME}`);
  if (problems.length) return { problems };
  let provenance;
  try {
    provenance = parseProvenance(readFileSync(join(dir, PROVENANCE_NAME), 'utf8'));
  } catch (error) {
    if (!(error instanceof ProvenanceError)) throw error;
    return { problems: error.problems };
  }
  if (provenance.tag !== tag) problems.push(`${PROVENANCE_NAME} is of ${provenance.tag}, not of ${tag}`);
  listed.delete(PROVENANCE_NAME);
  for (const n of new Set([...listed.keys(), ...Object.keys(provenance.assets)])) {
    if (listed.get(n) !== provenance.assets[n]) problems.push(`${n}: ${PROVENANCE_NAME} and ${SUMS_NAME} do not say the same about it`);
  }
  if (readFileSync(join(dir, PUBLIC_KEY_NAME), 'utf8') !== publicKeyText) problems.push(`${PUBLIC_KEY_NAME}: not the published key file`);
  return { problems, provenance };
}

/** The whole release folder: { problems, provenance }; no problems = genuine and complete. */
export function verifyRelease({ dir, tag, publicKeyText }) {
  const { raw, problem } = parsePublicKey(publicKeyText);
  if (problem) return { problems: [`the public key file ${problem}`] };
  if (tagProblems(tag).length) return checkContents({ dir, tag });
  const problems = [];
  for (const file of SIGNED_FILES) {
    const [data, sig] = [file, signatureName(file)].map((n) => join(dir, n));
    const missing = [data, sig].filter((p) => !existsSync(p));
    if (missing.length) problems.push(...missing.map((p) => `${p} is missing`));
    else problems.push(...[signatureProblem({ data: readFileSync(data), tag, file, text: readFileSync(sig, 'utf8'), raw })].filter(Boolean));
  }
  const contents = checkContents({ dir, tag, publicKeyText });
  return { problems: [...problems, ...contents.problems], provenance: contents.provenance };
}

// ------------------------------------------------------------------------------------------------------ CLI

export function main([command, ...rest]) {
  const allowed = { write: ['--dir', '--tag', '--identity'], verify: ['--dir', '--tag', '--public-key'] }[command] ?? [];
  const opts = {};
  let good = rest.length % 2 === 0;
  for (let i = 0; i < rest.length; i += 2) {
    good &&= allowed.includes(rest[i]);
    opts[rest[i].slice(2)] = rest[i + 1];
  }
  if (!good || !opts.dir || !opts.tag) {
    process.stderr.write(`usage: provenance.mjs write --dir DIR --tag TAG [--identity FILE] | verify --dir DIR --tag TAG [--public-key FILE]\n`);
    return 2;
  }
  const root = resolve(here, '../..');
  const { tag } = opts;
  const dir = resolve(opts.dir);
  let problems = [];
  try {
    if (command === 'write') {
      const identityFile = resolve(opts.identity ?? join(root, 'build/release', tag.replace(/^v/, ''), IDENTITY_NAME));
      const { commit, run, assets } = parseProvenance(writeProvenance({ dir, tag, root, identityFile }));
      process.stdout.write(`provenance: wrote ${join(dir, PROVENANCE_NAME)} (${tag}, commit ${commit}, run ${run}, ${Object.keys(assets).length} files)\n`);
    } else {
      const other = opts['public-key'];
      if (other && !existsSync(other)) refuse(`${other} does not exist`);
      const published = other ? { text: readFileSync(other, 'utf8') } : readPublishedKey(root);
      if (published.problem) refuse(published.problem);
      const result = verifyRelease({ dir, tag, publicKeyText: published.text });
      problems = result.problems;
      if (problems.length === 0) {
        process.stdout.write(`provenance: ${tag} is genuine: both signatures are by ${keyFingerprint(parsePublicKey(published.text).raw)} (${other ?? PUBLIC_KEY_FILE}),\n  every file matches ${SUMS_NAME}, built from commit ${result.provenance.commit} in run ${result.provenance.run}\n`);
      }
    }
  } catch (error) {
    if (!(error instanceof ProvenanceError)) throw error;
    problems = error.problems;
  }
  for (const p of problems) process.stderr.write(`  FAIL  ${p}\n`);
  return problems.length ? 1 : 0;
}

if (process.argv[1] && realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url))) process.exitCode = main(process.argv.slice(2));
