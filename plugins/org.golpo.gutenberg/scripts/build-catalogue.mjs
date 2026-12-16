#!/usr/bin/env node
// One-time generator of the frozen Project Gutenberg catalogue index (design D13, task 4.6).
//
// Usage (Node standard library only):
//   node scripts/build-catalogue.mjs --source <pg_catalog.csv> --date YYYY-MM-DD
//        [--out-index <file>] [--out-provenance <file>] [--budget <bytes>]
//   node scripts/build-catalogue.mjs --download
//        sends exactly ONE GET to the catalogue URL, keeps the file in a temporary folder outside the
//        repository, deletes it afterwards, and refuses when catalogue/provenance.json already exists.
//
// The CSV is untrusted data: it is parsed, never evaluated, and the generated TypeScript is emitted
// only through JSON.stringify of strings that have had control characters removed.
import { createHash } from 'node:crypto';
import { createReadStream, createWriteStream, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, join, relative, resolve, isAbsolute } from 'node:path';
import { fileURLToPath } from 'node:url';

export const GENERATOR_VERSION = 1;
export const CATALOGUE_URL = 'https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv';
export const INDEX_HEADER = 'golpo-gutenberg-index 1';
export const INDEX_BUDGET_BYTES = 2000000;
export const LANGUAGES = ['en', 'fr', 'de', 'es', 'it', 'nl', 'pt'];
export const MAX_TITLE_CODE_POINTS = 120;
export const MAX_AUTHORS = 3;
export const REQUIRED_COLUMNS = ['Text#', 'Type', 'Title', 'Language', 'Authors', 'Bookshelves'];
export const DROP_REASONS = [
  'not text',
  'malformed row',
  'invalid id',
  'duplicate id',
  'unsupported language',
  'missing title',
  'over budget',
];

const PLUGIN_DIR = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const DEFAULT_INDEX = join(PLUGIN_DIR, 'src/catalogue/index.generated.ts');
const DEFAULT_PROVENANCE = join(PLUGIN_DIR, 'catalogue/provenance.json');

// ------------------------------------------------------------------ CSV (RFC 4180)

/**
 * Parses CSV text into rows of fields. Quoted fields may hold commas, line breaks and doubled quotes.
 * Throws on an unterminated quoted field. Blank lines are skipped. A leading byte order mark is removed.
 */
export function parseCsv(input) {
  const text = input.charCodeAt(0) === 0xfeff ? input.slice(1) : input;
  const rows = [];
  let row = [];
  let field = '';
  let i = 0;
  const n = text.length;
  let rowHasContent = false;
  const endField = () => {
    row.push(field);
    field = '';
  };
  const endRow = () => {
    endField();
    if (rowHasContent || row.length > 1 || row[0] !== '') rows.push(row);
    row = [];
    rowHasContent = false;
  };
  while (i < n) {
    const c = text[i];
    if (c === '"' && field === '') {
      // quoted field
      i++;
      rowHasContent = true;
      let closed = false;
      while (i < n) {
        const q = text.indexOf('"', i);
        if (q === -1) break;
        field += text.slice(i, q);
        if (text[q + 1] === '"') {
          field += '"';
          i = q + 2;
        } else {
          i = q + 1;
          closed = true;
          break;
        }
      }
      if (!closed) throw new Error('CSV: unterminated quoted field');
      // after the closing quote only a separator or a row end may follow; anything else is kept literally
      while (i < n && text[i] !== ',' && text[i] !== '\n' && text[i] !== '\r') field += text[i++];
    } else if (c === ',') {
      rowHasContent = true;
      endField();
      i++;
    } else if (c === '\n' || c === '\r') {
      endRow();
      i += c === '\r' && text[i + 1] === '\n' ? 2 : 1;
    } else {
      rowHasContent = true;
      field += c;
      i++;
    }
  }
  if (field !== '' || row.length > 0 || rowHasContent) endRow();
  return rows;
}

// ------------------------------------------------------------------ cleaning

// Control characters, line and paragraph separators, bidirectional controls, the byte order mark,
// zero width characters and lone surrogates.
const TO_SPACE = /[\u0000-\u001f\u007f-\u009f\u2028\u2029]/g;
const TO_NOTHING = /[\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]/g;
const LONE_SURROGATE = /[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/g;

/** Strips what must never reach the index and turns `|` into a space (it separates authors). */
export function clean(value) {
  return value
    .replace(LONE_SURROGATE, '')
    .replace(TO_NOTHING, '')
    .replace(TO_SPACE, ' ')
    .replace(/\|/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

export function cleanTitle(raw) {
  const firstLine = raw.split(/\r\n|\n|\r|\u2028|\u2029/)[0];
  return Array.from(clean(firstLine)).slice(0, MAX_TITLE_CODE_POINTS).join('').trim();
}

const DATE_PART = /^\s*(?:(?:active|approximately|born|died|flourished|fl\.|ca?\.|b\.|d\.)\s*)?[\d?]*\s*(?:B\.?C\.?E?\.?|C\.?E\.?)?\s*-?\s*[\d?]*\s*(?:B\.?C\.?E?\.?|C\.?E\.?)?\s*$/i;

/** "Stoker, Bram, 1847-1912" becomes "Bram Stoker"; an entry carrying a [Role] gives null. */
export function convertAuthor(raw) {
  if (/\[[^\]]*\]/.test(raw)) return null;
  const parts = clean(raw)
    .split(',')
    .map((p) => p.trim())
    .filter((p) => p !== '');
  while (parts.length > 1 && /\d/.test(parts[parts.length - 1]) && DATE_PART.test(parts[parts.length - 1])) parts.pop();
  if (parts.length === 0) return null;
  const name = parts.length === 1 ? parts[0] : `${parts.slice(1).join(' ')} ${parts[0]}`;
  const out = clean(name);
  return out === '' ? null : out;
}

export function convertAuthors(raw) {
  const authors = [];
  for (const entry of raw.split('; ')) {
    const name = convertAuthor(entry);
    if (name !== null) authors.push(name);
    if (authors.length === MAX_AUTHORS) break;
  }
  return authors;
}

export function firstLanguage(raw) {
  return (raw.split(/[;,]/)[0] ?? '').trim().toLowerCase();
}

/** True when the row is on a shelf other than the broad "Category:" shelves. */
export function hasSpecificShelf(raw) {
  return raw
    .split(';')
    .map((s) => s.trim())
    .some((s) => s !== '' && !s.startsWith('Category:'));
}

// ------------------------------------------------------------------ the cut

function emptyCounts() {
  return Object.fromEntries(DROP_REASONS.map((r) => [r, 0]));
}

/** The module text, with the strings emitted only through JSON.stringify. */
export function renderModule(date, catalogue) {
  return (
    '// Generated by scripts/build-catalogue.mjs from one download of Project Gutenberg\'s catalogue file.\n' +
    '// Never edited by hand and never refreshed (design D13); see catalogue/provenance.json.\n' +
    `export const CATALOGUE_DATE = ${JSON.stringify(date)};\n` +
    `export const CATALOGUE = ${JSON.stringify(catalogue)};\n`
  );
}

const sha256 = (data) => createHash('sha256').update(data).digest('hex');
const jsonBytes = (s) => Buffer.byteLength(JSON.stringify(s)) - 2;

/**
 * Applies the cut to the CSV text. Pure and deterministic. The module file (and so the catalogue
 * string inside it) never passes `budget` bytes.
 */
export function buildCatalogue(csvText, { date, budget = INDEX_BUDGET_BYTES }) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) throw new Error(`the catalogue date must be YYYY-MM-DD, got ${JSON.stringify(date)}`);
  if (!Number.isInteger(budget) || budget <= 0 || budget > INDEX_BUDGET_BYTES) {
    throw new Error(`the budget must be a positive integer of at most ${INDEX_BUDGET_BYTES} bytes`);
  }
  const rows = parseCsv(csvText);
  if (rows.length === 0) throw new Error('the catalogue is empty: no header row');
  const header = rows[0].map((h) => h.trim());
  const col = {};
  for (const name of REQUIRED_COLUMNS) {
    const at = header.indexOf(name);
    if (at === -1) {
      throw new Error(`the catalogue lacks the column "${name}"; its columns are: ${header.map((h) => JSON.stringify(h)).join(', ')}`);
    }
    col[name] = at;
  }
  const dropped = emptyCounts();
  const candidates = [];
  const seen = new Set();
  const dataRows = rows.length - 1;
  for (let r = 1; r < rows.length; r++) {
    const f = rows[r];
    if (f.length !== header.length) {
      dropped['malformed row']++;
      continue;
    }
    if (f[col.Type].trim() !== 'Text') {
      dropped['not text']++;
      continue;
    }
    const idText = f[col['Text#']].trim();
    if (!/^[1-9]\d{0,8}$/.test(idText)) {
      dropped['invalid id']++;
      continue;
    }
    const id = Number(idText);
    if (seen.has(id)) {
      dropped['duplicate id']++;
      continue;
    }
    seen.add(id);
    const language = firstLanguage(f[col.Language]);
    if (!LANGUAGES.includes(language)) {
      dropped['unsupported language']++;
      continue;
    }
    const title = cleanTitle(f[col.Title]);
    if (title === '') {
      dropped['missing title']++;
      continue;
    }
    const authors = convertAuthors(f[col.Authors]).join(' | ');
    candidates.push({
      id,
      line: `${id}\t${title}\t${authors}\t${language}`,
      specific: hasSpecificShelf(f[col.Bookshelves]),
    });
  }
  // fixed order for the budget: specific shelves first, then the rest, each by ascending number
  const ordered = [...candidates];
  ordered.sort((a, b) => (a.specific === b.specific ? a.id - b.id : a.specific ? -1 : 1));
  let size = Buffer.byteLength(renderModule(date, INDEX_HEADER));
  const kept = [];
  for (const c of ordered) {
    const add = jsonBytes(`\n${c.line}`);
    if (size + add > budget) {
      dropped['over budget'] = ordered.length - kept.length;
      break;
    }
    size += add;
    kept.push(c);
  }
  kept.sort((a, b) => a.id - b.id);
  const catalogue = [INDEX_HEADER, ...kept.map((c) => c.line)].join('\n');
  const moduleText = renderModule(date, catalogue);
  const moduleBytes = Buffer.byteLength(moduleText);
  if (moduleBytes > budget) throw new Error(`internal error: the index module is ${moduleBytes} bytes, over the budget of ${budget}`);
  const perLanguage = Object.fromEntries(LANGUAGES.map((l) => [l, 0]));
  for (const c of kept) perLanguage[c.line.slice(c.line.lastIndexOf('\t') + 1)]++;
  return {
    moduleText,
    catalogue,
    counts: { read: dataRows, kept: kept.length, dropped, keptPerLanguage: perLanguage },
    index: {
      sha256: sha256(catalogue),
      bytes: Buffer.byteLength(catalogue),
      moduleSha256: sha256(moduleText),
      moduleBytes,
      budgetBytes: budget,
    },
  };
}

// ------------------------------------------------------------------ files

function writeOutputs({ result, source, download, date, indexPath, provenancePath }) {
  const provenance = {
    generatorVersion: GENERATOR_VERSION,
    catalogueDate: date,
    downloadedAt: download.downloadedAt,
    source: { url: source.url, httpStatus: download.httpStatus, file: source.file, bytes: source.bytes, sha256: source.sha256 },
    rows: result.counts,
    index: result.index,
  };
  mkdirSync(dirname(indexPath), { recursive: true });
  mkdirSync(dirname(provenancePath), { recursive: true });
  writeFileSync(indexPath, result.moduleText);
  writeFileSync(provenancePath, `${JSON.stringify(provenance, null, 2)}\n`);
  return provenance;
}

function hashFile(path) {
  return new Promise((ok, fail) => {
    const h = createHash('sha256');
    let bytes = 0;
    createReadStream(path)
      .on('data', (d) => {
        h.update(d);
        bytes += d.length;
      })
      .on('error', fail)
      .on('end', () => ok({ sha256: h.digest('hex'), bytes }));
  });
}

/** Generates from a local CSV file. Refuses to overwrite an existing provenance file. */
export async function generateFromSource({ sourcePath, date, budget, indexPath = DEFAULT_INDEX, provenancePath = DEFAULT_PROVENANCE }) {
  if (existsSync(provenancePath)) throw new Error(`refusing: ${provenancePath} already exists; the catalogue is never refreshed`);
  const { sha256: digest, bytes } = await hashFile(sourcePath);
  const result = buildCatalogue(readFileSync(sourcePath, 'utf8'), { date, budget });
  return writeOutputs({
    result,
    source: { url: null, file: basename(sourcePath), bytes, sha256: digest },
    download: { downloadedAt: null, httpStatus: null },
    date,
    indexPath,
    provenancePath,
  });
}

/** The User-Agent of design D13, built from src/contact.ts and package.json. */
export function userAgent(pluginDir = PLUGIN_DIR) {
  const contactSource = readFileSync(join(pluginDir, 'src/contact.ts'), 'utf8');
  const match = /^export const CONTACT = '([^'\n]+)';$/m.exec(contactSource);
  if (!match) throw new Error('src/contact.ts has no CONTACT constant');
  const { version } = JSON.parse(readFileSync(join(pluginDir, 'package.json'), 'utf8'));
  return `Golpo/${version} (plugin org.golpo.gutenberg; +${match[1]})`;
}

/**
 * Sends exactly one GET (the `fetchFn` is injected so tests never reach the network), streams the
 * body to a temporary file outside the repository, generates, and deletes the temporary folder.
 */
export async function generateByDownload({
  fetchFn,
  now = () => new Date(),
  tmpRoot = tmpdir(),
  pluginDir = PLUGIN_DIR,
  indexPath = join(pluginDir, 'src/catalogue/index.generated.ts'),
  provenancePath = join(pluginDir, 'catalogue/provenance.json'),
  budget,
}) {
  if (existsSync(provenancePath)) throw new Error(`refusing to download: ${provenancePath} already exists; the catalogue is never refreshed`);
  const agent = userAgent(pluginDir);
  const dir = mkdtempSync(join(tmpRoot, 'golpo-gutenberg-'));
  const rel = relative(resolve(pluginDir, '..', '..'), dir);
  if (!rel.startsWith('..') && !isAbsolute(rel)) {
    rmSync(dir, { recursive: true, force: true });
    throw new Error('the temporary folder must be outside the repository');
  }
  try {
    const file = join(dir, 'pg_catalog.csv');
    const downloadedAt = now();
    // redirect: 'error' keeps this one GET one request
    const response = await fetchFn(CATALOGUE_URL, { method: 'GET', headers: { 'User-Agent': agent }, redirect: 'error' });
    if (response.status !== 200) throw new Error(`the catalogue request answered HTTP ${response.status}; nothing was written`);
    const hash = createHash('sha256');
    let bytes = 0;
    const out = createWriteStream(file);
    const finished = new Promise((ok, fail) => out.on('finish', ok).on('error', fail));
    for await (const chunk of response.body) {
      hash.update(chunk);
      bytes += chunk.length;
      if (!out.write(chunk)) await new Promise((ok) => out.once('drain', ok));
    }
    out.end();
    await finished;
    const iso = downloadedAt.toISOString();
    const date = iso.slice(0, 10);
    const result = buildCatalogue(readFileSync(file, 'utf8'), { date, budget });
    return writeOutputs({
      result,
      source: { url: CATALOGUE_URL, file: 'pg_catalog.csv', bytes, sha256: hash.digest('hex') },
      download: { downloadedAt: iso.replace(/\.\d{3}Z$/, 'Z'), httpStatus: response.status },
      date,
      indexPath,
      provenancePath,
    });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

// ------------------------------------------------------------------ command line

export function parseArgs(argv) {
  const opts = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    const value = () => {
      if (i + 1 >= argv.length) throw new Error(`${a} needs a value`);
      return argv[++i];
    };
    if (a === '--download') opts.download = true;
    else if (a === '--source') opts.source = value();
    else if (a === '--date') opts.date = value();
    else if (a === '--out-index') opts.indexPath = resolve(value());
    else if (a === '--out-provenance') opts.provenancePath = resolve(value());
    else if (a === '--budget') opts.budget = Number(value());
    else throw new Error(`unknown argument ${a}`);
  }
  if (Boolean(opts.download) === Boolean(opts.source)) throw new Error('give exactly one of --source <file> or --download');
  if (opts.download && opts.date) throw new Error('--date is for --source only; a download is dated by the clock');
  if (opts.source && !opts.date) throw new Error('--source needs --date YYYY-MM-DD (the generator never reads the clock for a local file)');
  return opts;
}

export async function main(argv, { fetchFn = globalThis.fetch, log = console.log } = {}) {
  const opts = parseArgs(argv);
  const paths = {};
  if (opts.indexPath) paths.indexPath = opts.indexPath;
  if (opts.provenancePath) paths.provenancePath = opts.provenancePath;
  const provenance = opts.download
    ? await generateByDownload({ fetchFn, budget: opts.budget, ...paths })
    : await generateFromSource({ sourcePath: resolve(opts.source), date: opts.date, budget: opts.budget, ...paths });
  log(`kept ${provenance.rows.kept} of ${provenance.rows.read} rows; index ${provenance.index.moduleBytes} bytes`);
  return provenance;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main(process.argv.slice(2)).catch((error) => {
    console.error(`build-catalogue: ${error.message}`);
    process.exit(1);
  });
}
