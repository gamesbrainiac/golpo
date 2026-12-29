// Release check of the AltStore source (add-open-distribution task 3.5, spec "Source is validated against a
// pinned schema" and "Source matches the published IPA"). Reads files only; the one request it can make is the
// optional look at AltStore's published format notes, and only when --notes-url is given.
//
// CLI:
//   node source-check.mjs --source <source.json> --assets <release assets dir> --version <x.y.z>
//        [--art <dir>] [--notes-copy <file>] [--notes-url <url>] [--timeout <ms>]
//   node source-check.mjs record-notes --notes-url <url> [--notes-copy <file>] [--timeout <ms>]
//   Checks, each printed as `  ok    ...` or `  FAIL  <field>: expected <x>, found <y>`:
//     schema    the source passes the pinned schema and the code-level rules (schema/validate.mjs)
//     entry     the source lists the release version
//     url       that entry's downloadURL is the release's IPA asset URL, and the asset is in the assets folder
//     size      that entry's size equals the IPA's size in bytes
//     checksum  the IPA's SHA-256 is listed, with the same value, in SHA256SUMS of the assets folder
//     art       every file the source references (icon, screenshots) is in the --art folder (default
//               tools/release/altstore; matched by the last segment of the URL), is a PNG and has the size its role
//               asks for (ART_RULES below); nothing is made up
//   Only the entry of --version is compared with the assets: earlier entries are kept as they are and their
//   IPAs are not in the folder (the schema still covers them).
//   Then, only with --notes-url (the word `official` means NOTES_URL below): the format notes of AltStore are fetched (timeout, generic client name, nothing
//   about the user or project) and compared with the copy beside the schema (schema/altstore-format-notes.txt).
//   A difference, a missing copy or an unreachable page is a `  WARN` line, never a failure.
//   Exit 0 when no FAIL line, 1 otherwise, 2 on bad usage.
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assetUrl } from './altstore.mjs';
import { AssetError, checkedVersion, ipaName, parseSums, SUMS_NAME } from './assets.mjs';
import { validateSource } from './schema/validate.mjs';

const here = dirname(fileURLToPath(import.meta.url));
export const ART_DIR = join(here, 'altstore');
export const NOTES_COPY = join(here, 'schema', 'altstore-format-notes.txt');
/** AltStore's own page about the source format; read only by the make target. */
export const NOTES_URL = 'https://faq.altstore.io/developers/make-a-source';
export const CLIENT_NAME = 'golpo-release-check';
export const NOTES_TIMEOUT_MS = 10_000;

const show = (v) => (v === undefined ? 'nothing' : typeof v === 'string' ? JSON.stringify(v) : JSON.stringify(v));
const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');
const lastSegment = (url) => (typeof url === 'string' ? url.split('?')[0].split('/').filter(Boolean).at(-1) : undefined);
const isFile = (file) => existsSync(file) && statSync(file).isFile();

/** Fetched or kept notes made comparable: line ends, trailing blanks and outer blank lines do not count. */
export const normalizeNotes = (text) => text.replace(/\r\n?/g, '\n').split('\n').map((l) => l.trimEnd()).join('\n').trim();

/**
 * The file checks. Returns { ok: [text], fail: [text] }. `source` is the parsed JSON; `version` the release version.
 * Never throws for a bad input; a problem is a `fail` line.
 */
export function checkSource({ source, assetsDir, version, artDir = ART_DIR, art }) {
  const ok = [];
  const fail = [];
  let name;
  try {
    name = checkedVersion(version);
  } catch (error) {
    return { ok, fail: error.problems };
  }
  const schemaErrors = validateSource(source);
  if (schemaErrors.length) for (const e of schemaErrors) fail.push(`schema ${e.path}: ${e.message}`);
  else ok.push('schema: the source passes the pinned schema');

  const app = source?.apps?.[0];
  const entries = Array.isArray(app?.versions) ? app.versions : [];
  const entryIndex = entries.findIndex((v) => v?.version === name);
  const at = `$.apps[0].versions[${entryIndex}]`;
  const entry = entries[entryIndex];
  if (!entry) {
    fail.push(`$.apps[0].versions: expected an entry for version ${name}, found ${show(entries.map((v) => v?.version))}`);
  } else {
    ok.push(`entry: ${at} is version ${name}`);
    checkEntry({ entry, at, name, assetsDir, ok, fail });
  }
  checkArt({ source, artDir, art, ok, fail });
  return { ok, fail };
}

function checkEntry({ entry, at, name, assetsDir, ok, fail }) {
  const ipa = ipaName(name);
  const assets = existsSync(assetsDir) && statSync(assetsDir).isDirectory() ? readdirSync(assetsDir).sort() : null;
  if (assets === null) {
    fail.push(`assets: expected a folder of the release assets, found ${show(assetsDir)} which is not a folder`);
    return;
  }
  // url: canonical address of this release's IPA, and the asset is really there
  const expectedUrl = assetUrl(name);
  if (entry.downloadURL !== expectedUrl) {
    fail.push(`${at}.downloadURL: expected ${show(expectedUrl)}, found ${show(entry.downloadURL)}`);
    const wanted = lastSegment(entry.downloadURL);
    if (typeof wanted === 'string' && !assets.includes(wanted)) {
      fail.push(`${at}.downloadURL: expected an asset of release v${name} (${assets.join(', ') || 'no files'}), found ${show(wanted)}, which is not in ${assetsDir}`);
    }
  } else if (!assets.includes(ipa)) {
    fail.push(`${at}.downloadURL: expected the asset ${show(ipa)} in ${assetsDir}, found ${show(assets)}`);
  } else {
    ok.push(`url: ${at}.downloadURL is the asset ${ipa}`);
  }
  if (!assets.includes(ipa)) {
    if (entry.downloadURL === expectedUrl) return;
    fail.push(`${ipa}: expected the IPA in ${assetsDir}, found nothing; size and checksum cannot be checked`);
    return;
  }
  const bytes = readFileSync(join(assetsDir, ipa));
  // size
  if (entry.size !== bytes.length) fail.push(`${at}.size: expected ${bytes.length} (the size of ${ipa}), found ${show(entry.size)}`);
  else ok.push(`size: ${at}.size is ${bytes.length}, the size of ${ipa}`);
  // checksum
  const actual = sha256(bytes);
  if (!assets.includes(SUMS_NAME)) {
    fail.push(`${SUMS_NAME}: expected the file in ${assetsDir}, found ${show(assets)}`);
    return;
  }
  let listed;
  try {
    listed = parseSums(readFileSync(join(assetsDir, SUMS_NAME), 'utf8'));
  } catch (error) {
    if (!(error instanceof AssetError)) throw error;
    for (const p of error.problems) fail.push(`${SUMS_NAME}: expected a valid checksum list, found: ${p}`);
    return;
  }
  const line = listed.find((e) => e.name === ipa);
  if (!line) fail.push(`${SUMS_NAME}: expected a line for ${ipa} with ${actual}, found ${show(listed.map((e) => e.name))} (the IPA is not listed)`);
  else if (line.hash !== actual) fail.push(`${SUMS_NAME}: expected ${actual} for ${ipa} (its SHA-256), found ${line.hash}`);
  else ok.push(`checksum: ${ipa} is listed in ${SUMS_NAME} with ${actual}`);
}

/** The width and height of a PNG from its signature and header chunk, or null when the bytes are not a PNG. */
export function pngSize(bytes) {
  const signature = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  if (bytes.length < 24 || !bytes.subarray(0, 8).equals(signature) || bytes.subarray(12, 16).toString('latin1') !== 'IHDR') return null;
  return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20) };
}

/** What each referenced picture must be: a PNG, and for the icon and the screenshots a size AltStore shows well. */
export const ART_RULES = Object.freeze({
  icon: { text: 'a square PNG of 256 to 1024 px', ok: ({ width, height }) => width === height && width >= 256 && width <= 1024 },
  screenshot: { text: 'a portrait PNG of 600 to 2000 px wide and 1.5 to 2.5 times as high as wide', ok: ({ width, height }) => width >= 600 && width <= 2000 && height >= 1.5 * width && height <= 2.5 * width },
  header: { text: 'a PNG', ok: () => true },
});

/** `art`, when given, is a Map of file name -> bytes that were read already (the release step commits those very bytes). */
function checkArt({ source, artDir, art, ok, fail }) {
  const app = source?.apps?.[0];
  const refs = [['$.iconURL', source?.iconURL, 'icon'], ['$.headerURL', source?.headerURL, 'header'], ['$.apps[0].iconURL', app?.iconURL, 'icon']];
  (Array.isArray(app?.screenshotURLs) ? app.screenshotURLs : []).forEach((u, i) => refs.push([`$.apps[0].screenshotURLs[${i}]`, u, 'screenshot']));
  let bad = 0;
  let present = 0;
  for (const [path, url, role] of refs) {
    if (url === undefined) continue;
    const file = lastSegment(url);
    if (!file || !(art ? art.has(file) : isFile(join(artDir, file)))) {
      bad += 1;
      fail.push(`${path}: expected the file ${show(file)} in ${artDir}, found none (the artwork is not there; it is not made up)`);
      continue;
    }
    const size = pngSize(art ? art.get(file) : readFileSync(join(artDir, file)));
    if (!size) {
      bad += 1;
      fail.push(`${path}: expected ${show(file)} to be a PNG picture, found a file that is not a PNG (${join(artDir, file)})`);
    } else if (!ART_RULES[role].ok(size)) {
      bad += 1;
      fail.push(`${path}: expected ${show(file)} to be ${ART_RULES[role].text}, found ${size.width}x${size.height} px`);
    } else present += 1;
  }
  if (!bad && present) ok.push(`art: ${present} referenced file(s) in ${artDir} are present, PNG and of the right size`);
}

// ------------------------------------------------------------------------------------------ format notes

async function fetchNotes(url, timeoutMs, fetchFn = fetch) {
  try {
    const res = await fetchFn(url, { headers: { 'user-agent': CLIENT_NAME, accept: 'text/html,text/plain,*/*' }, signal: AbortSignal.timeout(timeoutMs), redirect: 'follow' });
    if (!res.ok) return { error: `HTTP ${res.status}` };
    return { text: await res.text() };
  } catch (error) {
    return { error: error?.name === 'TimeoutError' ? `no answer within ${timeoutMs} ms` : (error?.cause?.code ?? error?.message ?? String(error)) };
  }
}

/** Warnings only: { ok: [text], warn: [text] }. Never fails the release. */
export async function checkNotes({ url, copyFile = NOTES_COPY, timeoutMs = NOTES_TIMEOUT_MS, fetchFn }) {
  const live = await fetchNotes(url, timeoutMs, fetchFn);
  if (live.error) return { ok: [], warn: [`format notes: notice, not checked: ${url} is not reachable (${live.error}); the copy in ${copyFile} was not compared`] };
  if (!isFile(copyFile)) {
    return { ok: [], warn: [`format notes: expected a copy in ${copyFile}, found none; the notes at ${url} could not be compared (record one with: node source-check.mjs record-notes --notes-url ${url})`] };
  }
  const kept = normalizeNotes(readFileSync(copyFile, 'utf8'));
  const found = normalizeNotes(live.text);
  if (kept === found) return { ok: [`format notes: ${url} equals the copy ${copyFile}`], warn: [] };
  return {
    ok: [],
    warn: [`format notes: expected the text of ${copyFile} (${kept.length} characters, SHA-256 ${sha256(Buffer.from(kept))}), found ${url} with ${found.length} characters, SHA-256 ${sha256(Buffer.from(found))}; AltStore's source format may have changed: read the page and, if it did, update the pinned schema and the copy (owner review)`],
  };
}

// ------------------------------------------------------------------------------------------------ CLI

const OPTIONS = ['--source', '--assets', '--version', '--art', '--notes-copy', '--notes-url', '--timeout'];
const USAGE = 'usage: source-check.mjs --source FILE --assets DIR --version X.Y.Z [--art DIR] [--notes-copy FILE] [--notes-url URL] [--timeout MS] | record-notes --notes-url URL [--notes-copy FILE] [--timeout MS]\n';

function parseArgs(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i += 2) {
    if (!OPTIONS.includes(argv[i]) || argv[i + 1] === undefined || Object.hasOwn(opts, argv[i].slice(2))) return null;
    opts[argv[i].slice(2)] = argv[i + 1];
  }
  return opts;
}

export async function main(argv, { out = process.stdout, err = process.stderr, fetchFn } = {}) {
  const record = argv[0] === 'record-notes';
  const opts = parseArgs(record ? argv.slice(1) : argv);
  const timeoutMs = opts?.timeout === undefined ? NOTES_TIMEOUT_MS : Number(opts.timeout);
  if (!opts || !(timeoutMs > 0) || (record ? !opts['notes-url'] : !(opts.source && opts.assets && opts.version))) {
    err.write(USAGE);
    return 2;
  }
  if (opts['notes-url'] === 'official') opts['notes-url'] = NOTES_URL;
  const copyFile = resolve(opts['notes-copy'] ?? NOTES_COPY);
  if (record) {
    const live = await fetchNotes(opts['notes-url'], timeoutMs, fetchFn);
    if (live.error) {
      err.write(`  FAIL  ${opts['notes-url']}: expected the format notes, found ${live.error}\n`);
      return 1;
    }
    mkdirSync(dirname(copyFile), { recursive: true });
    writeFileSync(copyFile, `${normalizeNotes(live.text)}\n`);
    out.write(`  ok    wrote ${copyFile}; the owner reviews it before it is committed\n`);
    return 0;
  }
  let source;
  const sourceFile = resolve(opts.source);
  try {
    source = JSON.parse(readFileSync(sourceFile, 'utf8'));
  } catch (error) {
    err.write(`  FAIL  source: expected a JSON file at ${sourceFile}, found ${error.code === 'ENOENT' ? 'no file' : error.message}\n`);
    return 1;
  }
  const result = checkSource({ source, assetsDir: resolve(opts.assets), version: opts.version, artDir: resolve(opts.art ?? ART_DIR) });
  const warn = [];
  if (opts['notes-url']) {
    const notes = await checkNotes({ url: opts['notes-url'], copyFile, timeoutMs, fetchFn });
    result.ok.push(...notes.ok);
    warn.push(...notes.warn);
  }
  for (const t of result.ok) out.write(`  ok    ${t}\n`);
  for (const t of warn) out.write(`  WARN  ${t}\n`);
  for (const t of result.fail) out.write(`  FAIL  ${t}\n`);
  if (result.fail.length) {
    err.write(`release-check-source: ${result.fail.length} problem(s); nothing is published on a failing check\n`);
    return 1;
  }
  out.write(`  source ${opts.source} is consistent with the assets of ${opts.version}\n`);
  return 0;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exitCode = await main(process.argv.slice(2));
