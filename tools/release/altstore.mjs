// AltStore source generator (add-open-distribution task 3.4, design D3/D4, spec "Source content").
// Adds one version entry to the AltStore source JSON, or removes a withdrawn one, and writes the result only
// when it passes the pinned validator (schema/validate.mjs). No network, no upload, no tag, no signing, no clock:
// every input is an argument or a file, so the same input on the same source gives the same bytes.
//
// CLI:
//   node altstore.mjs add --version <x.y.z> --ipa <file> --date <YYYY-MM-DDTHH:MM:SSZ>
//        (--notes <text> | --notes-file <file>) [--source <file>] [--base <file>] [--permissions <file>]
//        [--url <ipa url>] [--out <file>]
//   node altstore.mjs withdraw --version <x.y.z> --source <file> [--out <file>]
//   --source  the existing source; when it does not exist yet, --base (a source JSON with the app's fixed
//             fields: name, identifier, apps[0] without versions) starts the first release
//   --ipa     the IPA file: its size in bytes is the entry's size
//   --url     optional; must equal the canonical release asset URL of the version (it is derived when omitted)
//   --permissions  JSON file { "entitlements": [...], "privacy": { "<Key>": "<plain text>" } } replacing the
//             app's permission descriptions (the pinned schema keeps them per app, not per version)
//   --out     defaults to --source (rewritten in place only after validation); a version entry is
//             inserted so that versions stay newest first; a version already listed is refused
//   The build number is the version code of version.mjs (one rule, one script); the minimum iOS version is 16.1.
//   Exit 0 and one `altstore: ...` line on stdout; exit 1 with one `altstore: <reason>` line on stderr and
//   nothing written; exit 2 on bad usage.
import { existsSync, readFileSync, renameSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { computeVersion, VersionError } from './version.mjs';
import { SCHEMA_FILE, validateSource } from './schema/validate.mjs';

export const RELEASES_REPOSITORY = 'gamesbrainiac/golpo-releases';
export const MIN_IOS = '16.1';

export class AltstoreError extends Error {}
const fail = (message) => {
  throw new AltstoreError(message);
};

export const assetUrl = (version) => `https://github.com/${RELEASES_REPOSITORY}/releases/download/v${version}/golpo-open-${version}.ipa`;

// Plain text only: AltStore shows notes as text, so markup stays literal (JSON-escaped), but control
// characters and line/paragraph separators are refused. \r\n becomes \n.
const BAD_TEXT = /[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u2028\u2029]/u;

export function cleanNotes(text, what = 'notes') {
  if (typeof text !== 'string') fail(`${what} is missing`);
  const normal = text.replace(/\r\n/g, '\n').trim();
  if (normal === '') fail(`${what} are empty`);
  const bad = BAD_TEXT.exec(normal);
  if (bad) fail(`${what} contain a control character (U+${bad[0].codePointAt(0).toString(16).toUpperCase().padStart(4, '0')})`);
  return normal;
}

function checkDate(date) {
  if (typeof date !== 'string' || date === '') fail('date is missing');
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})Z$/.exec(date);
  if (!m) fail(`date ${JSON.stringify(date)} is not YYYY-MM-DDTHH:MM:SSZ`);
  const parsed = new Date(date);
  if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 19) + 'Z' !== date) fail(`date ${JSON.stringify(date)} is not a real date and time`);
  return date;
}

function parseVersion(text) {
  if (typeof text !== 'string' || text === '') fail('version is missing');
  try {
    const v = computeVersion(`v${text}`);
    if (v.prerelease) fail(`version ${text} is a release candidate; release candidates are never listed in the source`);
    return v;
  } catch (e) {
    if (e instanceof VersionError) fail(e.message);
    throw e;
  }
}

/** The pinned schema for the one source that may list no version: what is left after the only release was withdrawn. */
function schemaWithoutVersions() {
  const schema = JSON.parse(readFileSync(SCHEMA_FILE, 'utf8'));
  delete schema.$defs.app.properties.versions.minItems;
  return schema;
}

function checked(source, schema) {
  const errors = validateSource(source, schema);
  if (errors.length > 0) fail(`the source would not validate: ${errors.map((e) => `${e.path}: ${e.message}`).join('; ')}`);
  return source;
}

/**
 * Pure: a new source with one version entry added. `source` must already hold the app (from the existing source
 * or the base). input: { version, size, date, notes, url?, permissions? }. Throws AltstoreError.
 */
export function addVersion(source, input) {
  const v = parseVersion(input.version);
  if (!Number.isInteger(input.size) || input.size < 1) fail('size must be a positive whole number of bytes');
  const date = checkDate(input.date);
  const notes = cleanNotes(input.notes);
  const url = assetUrl(v.name);
  if (input.url !== undefined && input.url !== url) fail(`url ${JSON.stringify(input.url)} is not the release asset of version ${v.name}; expected ${url}`);
  const next = structuredClone(source);
  const app = next?.apps?.[0];
  if (!app || typeof app !== 'object') fail('the source has no app to add a version to');
  app.versions = app.versions ?? [];
  const entry = {
    version: v.name,
    buildVersion: String(v.code),
    date,
    size: input.size,
    downloadURL: url,
    minOSVersion: MIN_IOS,
    localizedDescription: notes,
  };
  let at = app.versions.length;
  for (let i = 0; i < app.versions.length; i++) {
    const other = computeVersion(`v${app.versions[i].version}`);
    if (other.code === v.code) fail(`version ${v.name} is already listed in the source`);
    if (other.code < v.code) {
      at = i;
      break;
    }
  }
  app.versions.splice(at, 0, entry);
  if (input.permissions !== undefined) app.appPermissions = input.permissions;
  return checked(next);
}

/**
 * A new source without the withdrawn version; the rest of the history is kept. The only version is taken out just with
 * `mayBeEmpty`, which `make release-withdraw` sets: the app stays in the source with an empty list, and addVersion fills it again.
 */
export function withdrawVersion(source, versionText, { mayBeEmpty = false } = {}) {
  const v = parseVersion(versionText);
  const next = structuredClone(source);
  const app = next?.apps?.[0];
  const versions = app?.versions;
  if (!Array.isArray(versions)) fail('the source lists no versions');
  const at = versions.findIndex((e) => e.version === v.name);
  if (at < 0) fail(`version ${v.name} is not listed in the source`);
  if (versions.length === 1 && !mayBeEmpty) fail(`version ${v.name} is the only listed version; the source must list at least one`);
  versions.splice(at, 1);
  return checked(next, versions.length ? undefined : schemaWithoutVersions());
}

export const serialize = (source) => `${JSON.stringify(source, null, 2)}\n`;

function readJson(file, what) {
  let text;
  try {
    text = readFileSync(file, 'utf8');
  } catch (e) {
    fail(`cannot read ${what} ${file}: ${e.code ?? e.message}`);
  }
  try {
    return JSON.parse(text);
  } catch (e) {
    fail(`${what} ${file} is not JSON: ${e.message}`);
  }
}

function fileSize(file) {
  let st;
  try {
    st = statSync(file);
  } catch (e) {
    fail(`cannot read the IPA ${file}: ${e.code ?? e.message}`);
  }
  if (!st.isFile()) fail(`the IPA ${file} is not a file`);
  if (st.size === 0) fail(`the IPA ${file} is empty`);
  return st.size;
}

function write(file, text) {
  const tmp = join(dirname(file), `.${process.pid}.altstore.tmp`);
  try {
    writeFileSync(tmp, text);
    renameSync(tmp, file);
  } catch (e) {
    fail(`cannot write ${file}: ${e.code ?? e.message}`);
  }
}

const OPTIONS = {
  add: ['version', 'ipa', 'date', 'notes', 'notes-file', 'source', 'base', 'permissions', 'url', 'out'],
  withdraw: ['version', 'source', 'out'],
};

class UsageError extends Error {}

function parseArgs(argv) {
  const [command, ...rest] = argv;
  if (!OPTIONS[command]) throw new UsageError('expected the command add or withdraw');
  const opts = {};
  for (let i = 0; i < rest.length; i++) {
    const a = rest[i];
    const name = a.startsWith('--') ? a.slice(2) : null;
    if (name === null || !OPTIONS[command].includes(name)) throw new UsageError(`unexpected argument ${a}`);
    if (i + 1 >= rest.length) throw new UsageError(`option ${a} needs a value`);
    if (Object.hasOwn(opts, name)) throw new UsageError(`option ${a} given twice`);
    opts[name] = rest[++i];
  }
  return { command, opts };
}

function need(opts, name) {
  if (opts[name] === undefined) fail(`missing input --${name}`);
  return opts[name];
}

export function run(argv) {
  const { command, opts } = parseArgs(argv);
  if (opts.source === undefined && command === 'withdraw') fail('missing input --source');
  const out = opts.out ?? opts.source;
  if (out === undefined) fail('missing input --out (or --source to rewrite)');
  let result;
  if (command === 'withdraw') {
    parseVersion(need(opts, 'version'));
    result = withdrawVersion(readJson(opts.source, 'source'), opts.version);
  } else {
    need(opts, 'version');
    need(opts, 'date');
    if ((opts.notes === undefined) === (opts['notes-file'] === undefined)) fail('give exactly one of --notes and --notes-file');
    let notes = opts.notes;
    if (notes === undefined) {
      try {
        notes = readFileSync(opts['notes-file'], 'utf8');
      } catch (e) {
        fail(`cannot read notes file ${opts['notes-file']}: ${e.code ?? e.message}`);
      }
    }
    let base;
    if (opts.source !== undefined && existsSync(opts.source)) base = readJson(opts.source, 'source');
    else if (opts.base !== undefined) base = readJson(opts.base, 'base');
    else fail(opts.source === undefined ? 'missing input --source or --base' : `source ${opts.source} does not exist and no --base was given`);
    const permissions = opts.permissions === undefined ? undefined : readJson(opts.permissions, 'permissions');
    const size = fileSize(need(opts, 'ipa'));
    result = addVersion(base, { version: opts.version, size, date: opts.date, notes, url: opts.url, permissions });
  }
  write(out, serialize(result));
  return `${command === 'add' ? 'added' : 'withdrew'} ${opts.version} in ${out}`;
}

function main(argv) {
  try {
    process.stdout.write(`altstore: ${run(argv)}\n`);
    return 0;
  } catch (e) {
    if (e instanceof UsageError) {
      process.stderr.write(`altstore: ${e.message}; usage: altstore.mjs add|withdraw --version <x.y.z> ... (see the header of altstore.mjs)\n`);
      return 2;
    }
    if (!(e instanceof AltstoreError)) throw e;
    process.stderr.write(`altstore: ${e.message}\n`);
    return 1;
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv.slice(2));
