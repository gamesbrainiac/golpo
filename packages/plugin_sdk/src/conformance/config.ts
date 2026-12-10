// The author's inputs of the conformance suite (REF-114): `conformance.json` beside the manifest. The suite
// calls entry points the way the app's gateway does, with sample queries, ids and entries; where a plugin
// needs a particular one (a title that exists in its recorded fixtures) the author names it here. Everything is
// optional; without the file the suite uses generic samples and a plugin that answers them from its fixtures
// passes.
//
//   { "format": 1,
//     "settings":      { "pageSize": 5 },                           // the user's setting values
//     "secrets":       ["..."],                                      // values to keep out of logs
//     "secureStorage": { "accessToken": "..." },                     // values already in secure storage
//     "search":   { "queries": [{ "text": "mock", "author": "..." }], "pages": 3, "detailsId": "B001" },
//     "source":   { "id": "B003" },
//     "account":  { "signIn": true, "callbackQuery": "code=abc", "acquire": { "id": "B002" } },
//     "metadata": { "queries": [{ "title": "Dracula", "authors": ["Bram Stoker"], "isbn": "9780141439846" }] },
//     "progress": { "entries": [{ "bookId": "B001", "positionSeconds": 12.5, "finished": false }] },
//     "texts":    { "query": { "text": "dracula", "author": "stoker", "language": "en" }, "pages": 3,
//                   "downloads": [{ "id": "pg345", "format": "epub" }],        // default: the first text's first format
//                   "notOffered": { "id": "pg345", "format": "mobi" } },        // a format that text lacks (optional)
//     "errors":   [{ "entry": "getDetails", "args": ["missing"], "expect": { "code": "not-entitled", "reason": "not-found" } }] }
//
// The errors list holds calls that must fail: the plugin's fixtures answer them with a failure (a 404, a 429)
// and `expect` names the error the app should see (code, and optionally reason and retryAfterSeconds).
import { readFileSync } from 'node:fs';
import { canonicalLanguageTag } from '../contracts/text.js';

export const CONFORMANCE_CONFIG_FORMAT = 1;
export const CONFORMANCE_CONFIG_FILE = 'conformance.json';

export class ConformanceConfigError extends Error {
  override readonly name = 'ConformanceConfigError';
}

export interface SearchQuery {
  readonly text: string;
  readonly author?: string;
  readonly narrator?: string;
}

export interface TextQuery {
  readonly text: string;
  readonly author?: string;
  readonly language?: string;
}

export interface MetadataQuery {
  readonly title: string;
  readonly authors: readonly string[];
  readonly isbn?: string;
  readonly asin?: string;
}

export interface ProgressSample {
  readonly bookId: string;
  readonly positionSeconds: number;
  readonly finished: boolean;
  /** UTC ISO 8601 text; default: the mock clock's time. */
  readonly updatedAt?: string;
}

export interface ExpectedError {
  readonly code: string;
  readonly reason?: string;
  readonly retryAfterSeconds?: number;
}

export interface ErrorScenario {
  readonly entry: string;
  readonly args: readonly unknown[];
  readonly expect: ExpectedError;
}

export interface ConformanceConfig {
  readonly settings: Readonly<Record<string, unknown>>;
  readonly secrets: readonly string[];
  readonly secureStorage: Readonly<Record<string, string>>;
  readonly search: { readonly queries: readonly SearchQuery[]; readonly pages: number; readonly detailsId?: string };
  readonly source: { readonly id?: string };
  readonly account: { readonly signIn: boolean; readonly callbackQuery: string; readonly acquireId?: string };
  readonly metadata: { readonly queries: readonly MetadataQuery[] };
  readonly progress: { readonly entries: readonly ProgressSample[] };
  readonly texts: {
    readonly query: TextQuery;
    readonly pages: number;
    /** Texts to download, by id and wire format (`epub`, `mobi`, `txt`); empty: the first text of the first page. */
    readonly downloads: readonly { readonly id: string; readonly format: 'epub' | 'mobi' | 'txt' }[];
    /** A text and a format it does not offer: the plugin must answer `not-entitled` reason `not-found`. */
    readonly notOffered?: { readonly id: string; readonly format: 'epub' | 'mobi' | 'txt' };
  };
  readonly errors: readonly ErrorScenario[];
}

type Obj = Readonly<Record<string, unknown>>;

const isObj = (v: unknown): v is Obj => typeof v === 'object' && v !== null && !Array.isArray(v);

function fail(path: string, message: string): never {
  throw new ConformanceConfigError(`${CONFORMANCE_CONFIG_FILE}: ${path === '' ? '' : `${path}: `}${message}`);
}

function object(value: unknown, path: string, allowed: readonly string[]): Obj {
  if (!isObj(value)) return fail(path, 'expected an object');
  for (const key of Object.keys(value)) {
    if (!allowed.includes(key)) fail(`${path}${path === '' ? '' : '.'}${key}`, `unknown member (allowed: ${allowed.join(', ')})`);
  }
  return value;
}

function string(value: unknown, path: string): string {
  if (typeof value !== 'string' || value === '') return fail(path, 'expected a non-empty string');
  return value;
}

function optString(value: unknown, path: string): string | undefined {
  return value === undefined ? undefined : string(value, path);
}

function list<T>(value: unknown, path: string, item: (v: unknown, p: string) => T): T[] {
  if (!Array.isArray(value)) return fail(path, 'expected a list');
  return value.map((v, i) => item(v, `${path}[${i}]`));
}

function pages(value: unknown, path: string, fallback: number): number {
  if (value === undefined) return fallback;
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 1 || value > 20) return fail(path, 'expected an integer from 1 to 20');
  return value;
}

const searchQuery = (v: unknown, path: string): SearchQuery => {
  const o = object(v, path, ['text', 'author', 'narrator']);
  const author = optString(o['author'], `${path}.author`);
  const narrator = optString(o['narrator'], `${path}.narrator`);
  return { text: string(o['text'], `${path}.text`), ...(author === undefined ? {} : { author }), ...(narrator === undefined ? {} : { narrator }) };
};

const metadataQuery = (v: unknown, path: string): MetadataQuery => {
  const o = object(v, path, ['title', 'authors', 'isbn', 'asin']);
  const isbn = optString(o['isbn'], `${path}.isbn`);
  const asin = optString(o['asin'], `${path}.asin`);
  return {
    title: string(o['title'], `${path}.title`),
    authors: o['authors'] === undefined ? [] : list(o['authors'], `${path}.authors`, string),
    ...(isbn === undefined ? {} : { isbn }),
    ...(asin === undefined ? {} : { asin }),
  };
};

/** The host sends the canonical BCP 47 form of the language and refuses a tag it cannot canonicalise. */
function textLanguage(tag: string): string {
  return canonicalLanguageTag(tag) ?? fail('texts.query.language', `${JSON.stringify(tag)} is not a BCP 47 language tag: the app refuses the query (invalid-argument query.language)`);
}

const TEXT_FORMATS = ['epub', 'mobi', 'txt'] as const;

function textFormat(value: unknown, path: string): (typeof TEXT_FORMATS)[number] {
  const found = TEXT_FORMATS.find((f) => f === value);
  return found ?? fail(path, `expected one of ${TEXT_FORMATS.join(', ')} (lower case, as the host sends it)`);
}

const textRef = (v: unknown, path: string): { id: string; format: (typeof TEXT_FORMATS)[number] } => {
  const o = object(v, path, ['id', 'format']);
  return { id: string(o['id'], `${path}.id`), format: textFormat(o['format'], `${path}.format`) };
};

const DEFAULT_ENTRY = { bookId: 'conformance-book', positionSeconds: 12.5, finished: false } as const;

/** Parses the text of a `conformance.json`, applying the defaults. Throws ConformanceConfigError. */
export function parseConformanceConfig(text: string | undefined): ConformanceConfig {
  let doc: unknown = {};
  if (text !== undefined) {
    try {
      doc = JSON.parse(text);
    } catch {
      return fail('', 'not valid JSON');
    }
  }
  const root = object(doc, '', ['format', 'settings', 'secrets', 'secureStorage', 'search', 'source', 'account', 'metadata', 'progress', 'texts', 'errors']);
  if (root['format'] !== undefined && root['format'] !== CONFORMANCE_CONFIG_FORMAT) {
    fail('format', `unsupported format ${JSON.stringify(root['format'])} (this SDK reads format ${CONFORMANCE_CONFIG_FORMAT})`);
  }
  const search = root['search'] === undefined ? {} : object(root['search'], 'search', ['queries', 'pages', 'detailsId']);
  const source = root['source'] === undefined ? {} : object(root['source'], 'source', ['id']);
  const account = root['account'] === undefined ? {} : object(root['account'], 'account', ['signIn', 'callbackQuery', 'acquire']);
  const acquire = account['acquire'] === undefined ? {} : object(account['acquire'], 'account.acquire', ['id']);
  const metadata = root['metadata'] === undefined ? {} : object(root['metadata'], 'metadata', ['queries']);
  const progress = root['progress'] === undefined ? {} : object(root['progress'], 'progress', ['entries']);
  const texts = root['texts'] === undefined ? {} : object(root['texts'], 'texts', ['query', 'pages', 'downloads', 'notOffered']);
  const secureStorage = root['secureStorage'] === undefined ? {} : object(root['secureStorage'], 'secureStorage', Object.keys(root['secureStorage'] as Obj));
  if (account['signIn'] !== undefined && typeof account['signIn'] !== 'boolean') fail('account.signIn', 'expected true or false');
  const detailsId = optString(search['detailsId'], 'search.detailsId');
  const sourceId = optString(source['id'], 'source.id');
  const acquireId = optString(acquire['id'], 'account.acquire.id');
  const textQuery = texts['query'] === undefined ? { text: 'test' } : object(texts['query'], 'texts.query', ['text', 'author', 'language']);

  return {
    settings: root['settings'] === undefined ? {} : object(root['settings'], 'settings', Object.keys(root['settings'] as Obj)),
    secrets: root['secrets'] === undefined ? [] : list(root['secrets'], 'secrets', string),
    secureStorage: Object.fromEntries(Object.entries(secureStorage).map(([k, v]) => [k, string(v, `secureStorage.${k}`)])),
    search: {
      queries: search['queries'] === undefined ? [{ text: 'test' }] : list(search['queries'], 'search.queries', searchQuery),
      pages: pages(search['pages'], 'search.pages', 3),
      ...(detailsId === undefined ? {} : { detailsId }),
    },
    source: sourceId === undefined ? {} : { id: sourceId },
    account: {
      signIn: account['signIn'] !== false,
      callbackQuery: optString(account['callbackQuery'], 'account.callbackQuery') ?? 'code=conformance-code',
      ...(acquireId === undefined ? {} : { acquireId }),
    },
    metadata: {
      queries:
        metadata['queries'] === undefined
          ? [{ title: 'Dracula', authors: ['Bram Stoker'] }]
          : list(metadata['queries'], 'metadata.queries', metadataQuery),
    },
    progress: {
      entries:
        progress['entries'] === undefined
          ? [DEFAULT_ENTRY]
          : list(progress['entries'], 'progress.entries', (v, path): ProgressSample => {
              const o = object(v, path, ['bookId', 'positionSeconds', 'finished', 'updatedAt']);
              const updatedAt = optString(o['updatedAt'], `${path}.updatedAt`);
              const position = o['positionSeconds'] ?? DEFAULT_ENTRY.positionSeconds;
              if (typeof position !== 'number') return fail(`${path}.positionSeconds`, 'expected a number');
              return {
                bookId: string(o['bookId'], `${path}.bookId`),
                positionSeconds: position,
                finished: o['finished'] === true,
                ...(updatedAt === undefined ? {} : { updatedAt }),
              };
            }),
    },
    texts: {
      query: {
        text: string(textQuery['text'], 'texts.query.text'),
        ...(optString(textQuery['author'], 'texts.query.author') === undefined ? {} : { author: textQuery['author'] as string }),
        ...(optString(textQuery['language'], 'texts.query.language') === undefined ? {} : { language: textLanguage(textQuery['language'] as string) }),
      },
      pages: pages(texts['pages'], 'texts.pages', 3),
      downloads:
        texts['downloads'] === undefined
          ? []
          : list(texts['downloads'], 'texts.downloads', textRef),
      ...(texts['notOffered'] === undefined ? {} : { notOffered: textRef(texts['notOffered'], 'texts.notOffered') }),
    },
    errors:
      root['errors'] === undefined
        ? []
        : list(root['errors'], 'errors', (v, path): ErrorScenario => {
            const o = object(v, path, ['entry', 'args', 'expect']);
            const expect = object(o['expect'], `${path}.expect`, ['code', 'reason', 'retryAfterSeconds']);
            const reason = optString(expect['reason'], `${path}.expect.reason`);
            const retry = expect['retryAfterSeconds'];
            if (retry !== undefined && typeof retry !== 'number') fail(`${path}.expect.retryAfterSeconds`, 'expected a number');
            return {
              entry: string(o['entry'], `${path}.entry`),
              args: o['args'] === undefined ? [] : (Array.isArray(o['args']) ? (o['args'] as unknown[]) : fail(`${path}.args`, 'expected a list')),
              expect: {
                code: string(expect['code'], `${path}.expect.code`),
                ...(reason === undefined ? {} : { reason }),
                ...(typeof retry === 'number' ? { retryAfterSeconds: retry } : {}),
              },
            };
          }),
  };
}

/** Reads and parses a config file; a missing file means the defaults when `required` is false. */
export function loadConformanceConfig(file: string, required: boolean): ConformanceConfig {
  let text: string | undefined;
  try {
    text = readFileSync(file, 'utf8');
  } catch (e) {
    if (!required && (e as { code?: unknown }).code === 'ENOENT') return parseConformanceConfig(undefined);
    throw new ConformanceConfigError(`cannot read ${file}: ${(e as Error).message}`);
  }
  return parseConformanceConfig(text);
}
