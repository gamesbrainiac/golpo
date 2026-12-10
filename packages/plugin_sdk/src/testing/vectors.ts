// Loader for the language-neutral vectors in tools/plugin-fixtures/vectors/
// (REF-105). The Dart host runs the same files; schema: vectors/README.md.
//
// INTERNAL, test-only: it resolves the files by their path in the monorepo and
// is not exported from the published package (the vectors are not shipped, so
// a plugin author never needs them; the SDK's own tests run them).
//
// It checks the header and the shape every file shares (a known `format`, a
// `note`, integer `limits`, cases with a unique `name` and a `description`)
// and keeps the rest of each case untyped (`unknown` members); the code that
// runs a vector checks the members it reads. The file list is read from the
// directory, so a new vector file needs no change here.
import { readdirSync, readFileSync } from 'node:fs';

/** The `format` numbers this loader understands. */
export const VECTOR_FORMATS: readonly number[] = [1];

export const VECTORS_DIR = new URL('../../../../tools/plugin-fixtures/vectors/', import.meta.url);

export class VectorsError extends Error {
  override readonly name = 'VectorsError';
}

/** A case: `name` is unique within its section; the other members depend on the file. */
export interface VectorCase {
  readonly name: string;
  readonly description: string;
  readonly [member: string]: unknown;
}

export interface VectorFile {
  /** File name, for example `manifest.json`. */
  readonly file: string;
  readonly format: number;
  readonly note: string;
  /** The limits the cases assume, by the file's own names (empty when the header has none). */
  readonly limits: Readonly<Record<string, number>>;
  /** Every top-level array of cases, by member name (`cases`, `patternCases`, ...). */
  readonly sections: Readonly<Record<string, readonly VectorCase[]>>;
  /** The whole document, for header members such as `hostApiVersion`, `keyring` or `fixtureBase`. */
  readonly header: Readonly<Record<string, unknown>>;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

/** The vector file names (`*.json`) present in the directory, sorted. */
export function listVectorFiles(dir: URL = VECTORS_DIR): string[] {
  return readdirSync(dir)
    .filter((file) => file.endsWith('.json'))
    .sort();
}

/** Parses and checks the text of a vector file. Throws VectorsError. */
export function parseVectors(file: string, text: string): VectorFile {
  const fail = (message: string): never => {
    throw new VectorsError(`${file}: ${message}`);
  };
  let doc: unknown;
  try {
    doc = JSON.parse(text);
  } catch {
    return fail('not valid JSON');
  }
  if (!isRecord(doc)) return fail('top level is not an object');

  const format = doc['format'];
  if (typeof format !== 'number' || !VECTOR_FORMATS.includes(format)) {
    return fail(`unsupported format ${JSON.stringify(format)} (known: ${VECTOR_FORMATS.join(', ')})`);
  }
  const note = doc['note'];
  if (typeof note !== 'string') return fail('"note" is missing or not a string');

  const limits: Record<string, number> = {};
  const rawLimits = doc['limits'];
  if (rawLimits !== undefined) {
    if (!isRecord(rawLimits)) return fail('"limits" is not an object');
    for (const [key, value] of Object.entries(rawLimits)) {
      if (typeof value !== 'number' || !Number.isSafeInteger(value)) return fail(`limits.${key} is not an integer`);
      limits[key] = value;
    }
  }

  const sections: Record<string, VectorCase[]> = {};
  for (const [member, value] of Object.entries(doc)) {
    if (!Array.isArray(value)) continue;
    const names = new Set<string>();
    const cases: VectorCase[] = [];
    value.forEach((entry: unknown, index) => {
      const where = `${member}[${index}]`;
      if (!isRecord(entry)) return fail(`${where} is not an object`);
      const { name, description } = entry;
      if (typeof name !== 'string' || name === '') return fail(`${where} has no "name"`);
      if (typeof description !== 'string' || description === '') return fail(`${where} (${name}) has no "description"`);
      if (names.has(name)) return fail(`${member}: duplicate case name "${name}"`);
      names.add(name);
      cases.push(entry as VectorCase);
    });
    if (cases.length === 0) return fail(`${member} is empty`);
    sections[member] = cases;
  }
  if (Object.keys(sections).length === 0) return fail('has no cases');
  return { file, format, note, limits, sections, header: doc };
}

/** Loads one vector file by name (`manifest.json`; the `.json` may be left off). */
export function loadVectors(name: string, dir: URL = VECTORS_DIR): VectorFile {
  const file = name.endsWith('.json') ? name : `${name}.json`;
  if (file.includes('/') || file.includes('\\')) throw new VectorsError(`${file}: not a plain file name`);
  let text: string;
  try {
    text = readFileSync(new URL(file, dir), 'utf8');
  } catch {
    throw new VectorsError(`${file}: cannot read from ${dir.pathname}`);
  }
  return parseVectors(file, text);
}

/** The cases of one section, or an error naming the sections that exist. */
export function casesOf(vectors: VectorFile, section: string): readonly VectorCase[] {
  const cases = vectors.sections[section];
  if (cases === undefined) {
    throw new VectorsError(
      `${vectors.file}: no section "${section}" (has: ${Object.keys(vectors.sections).join(', ')})`,
    );
  }
  return cases;
}
