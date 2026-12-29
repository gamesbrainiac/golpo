// The result validators of every entry point, ported from
// packages/golpo_core/lib/src/plugins/contracts/: the same accept, drop and reject decisions
// with the same issue paths and reasons, held to them by the shared vectors
// (tools/plugin-fixtures/vectors/contracts.json, test/contracts.test.ts). The values come out as the JSON
// the vectors record: ids and text cleaned, URLs normalised, timestamps as UTC text.
import { getLimits } from '../policy/limits.js';
import {
  asExactInteger,
  asJsonObject,
  type ContractContext,
  IssueLog,
  ObjectReader,
} from './reader.js';
import {
  type ContractIssue,
  type ContractRejected,
  type ContractResult,
  INVALID_DESCRIPTOR,
  reject,
  UNSUPPORTED_CIPHER,
} from './result.js';
import { readItemTags } from './tags.js';
import { canonicalLanguageTag, isoTimestamp, isValidOpaqueId, parseContractTimestamp, parseReleaseDate, readDisplayText } from './text.js';

const limits = () => getLimits().contracts;

// ---- value shapes ------------------------------------------------------------------------------------

export type Availability = 'owned' | 'free' | { readonly credits: number };

export interface BookItem {
  readonly id: string;
  readonly title: string;
  readonly authors: readonly string[];
  readonly narrators: readonly string[];
  readonly durationSeconds?: number;
  readonly coverUrl?: string;
  readonly availability: Availability;
  /** Left out when no tag is kept. */
  readonly tags?: readonly string[];
}

export interface SearchPage {
  readonly items: readonly BookItem[];
  readonly nextPage?: string;
}

export interface Chapter {
  readonly title: string;
  readonly durationSeconds?: number;
}

export interface BookDetails extends BookItem {
  readonly description?: string;
  readonly publisher?: string;
  readonly releaseDate?: string;
  readonly language?: string;
  readonly series?: { readonly name: string; readonly position?: number };
  readonly chapters: readonly Chapter[];
  readonly sampleUrl?: string;
  readonly sizeBytes?: number;
  readonly acquireMethods: readonly ('free' | 'credit')[];
}

export interface MetadataCandidate extends BookDetails {
  readonly confidence: number;
}

export interface AccountSummary {
  readonly signedIn: boolean;
  readonly displayName?: string;
  readonly creditBalance?: number;
  readonly ownedCount?: number;
}

export interface ProgressEntry {
  readonly bookId: string;
  readonly positionSeconds: number;
  readonly finished: boolean;
  readonly updatedAt: string;
}

export interface DownloadFile {
  readonly url: string;
  readonly sizeBytes: number;
  readonly mimeType: string;
  readonly sha256?: string;
  readonly headers: Readonly<Record<string, string>>;
  readonly iv?: string;
}

export interface DownloadDescriptor {
  readonly files: readonly DownloadFile[];
  readonly chapters: readonly Chapter[];
  readonly contentKey?: { readonly scheme: string; readonly key: string; readonly iv?: string; readonly perFile: boolean };
  readonly expiresAt?: string;
}

export interface TextFormatOffer {
  readonly format: 'epub' | 'mobi' | 'txt';
  readonly sizeBytes?: number;
  readonly label?: string;
}

export interface TextItem {
  readonly id: string;
  readonly title: string;
  readonly authors: readonly string[];
  readonly language?: string;
  readonly formats: readonly TextFormatOffer[];
}

export interface TextSearchPage {
  readonly items: readonly TextItem[];
  readonly nextPage?: string;
}

export interface TextDownloadDescriptor {
  readonly file: { readonly url: string; readonly sizeBytes?: number; readonly sha256?: string; readonly headers: Readonly<Record<string, string>> };
  readonly format: 'epub' | 'mobi' | 'txt';
  readonly expiresAt?: string;
}

const issue = (kind: ContractIssue['kind'], path: string, reason: ContractIssue['reason'], index?: number): ContractIssue =>
  index === undefined ? { kind, path, reason } : { kind, path, reason, index };

// ---- search ----------------------------------------------------------------------------------------

/** Validates the result of `search`. */
export function validateSearchResult(json: unknown, context: ContractContext): ContractResult<SearchPage> {
  const root = ObjectReader.of(json, '');
  if (root === undefined) return reject('not-an-object', '');
  const rawItems = root.list('items', true);
  if (rawItems === undefined) return reject(root.fatal?.reason ?? 'not-a-list', 'items');
  const log = new IssueLog();
  const nextPage = readPageToken(root.raw('nextPage'), log);
  const items: BookItem[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < rawItems.length; i++) {
    if (items.length >= limits().maxSearchItems) {
      log.add(issue('truncated', 'items', 'too-many', i));
      break;
    }
    const item = readListedItem(rawItems[i], `items[${i}]`, i, context, log, seen, readBookItem, (x) => x.id);
    if (item !== undefined) items.push(item);
  }
  return log.accept(nextPage === undefined ? { items } : { items, nextPage });
}

/** Reads an optional opaque page token; an invalid one is dropped with an issue. */
function readPageToken(raw: unknown, log: IssueLog): string | undefined {
  if (raw === undefined || raw === null) return undefined;
  if (typeof raw === 'string' && isValidOpaqueId(raw, limits().pageTokenMaxLength)) return raw;
  log.add(issue('field-dropped', 'nextPage', typeof raw === 'string' ? 'invalid-id' : 'wrong-type'));
  return undefined;
}

/** Validates one element of a result list with `read`, applying the shared per-item drop rules. */
function readListedItem<T>(
  element: unknown,
  path: string,
  index: number,
  context: ContractContext,
  log: IssueLog,
  seen: Set<string>,
  read: (reader: ObjectReader, context: ContractContext) => T | undefined,
  idOf: (value: T) => string,
): T | undefined {
  const reader = ObjectReader.of(element, path, index);
  if (reader === undefined) {
    log.add(issue('item-dropped', path, 'not-an-object', index));
    return undefined;
  }
  const value = read(reader, context);
  const fatal = reader.fatal;
  if (value === undefined || fatal !== undefined) {
    log.add(fatal ?? issue('item-dropped', path, 'wrong-type', index));
    return undefined;
  }
  if (seen.has(idOf(value))) {
    log.add(issue('item-dropped', path, 'duplicate-id', index));
    return undefined;
  }
  seen.add(idOf(value));
  log.addAll(reader.issues);
  return value;
}

function readBookItem(r: ObjectReader, context: ContractContext): BookItem | undefined {
  const c = limits();
  const id = r.id('id');
  const title = r.text('title', { maxLength: c.titleMaxLength, required: true });
  const authors = readPeople(r, 'authors', true);
  const narrators = readPeople(r, 'narrators', false);
  const durationSeconds = r.integer('durationSeconds', { max: c.maxDurationSeconds });
  const coverUrl = r.url('coverUrl', { allowlist: context.coverUrlsMustBeAllowlisted === true ? context.allowlist : undefined });
  const availability = readAvailability(r);
  const tags = readItemTags(r, context.itemTagsAllowed === true);
  if (r.fatal !== undefined || id === undefined || title === undefined || authors === undefined || availability === undefined) return undefined;
  return {
    id,
    title,
    authors,
    narrators: narrators ?? [],
    ...(durationSeconds === undefined ? {} : { durationSeconds }),
    ...(coverUrl === undefined ? {} : { coverUrl }),
    availability,
    ...(tags.length === 0 ? {} : { tags }),
  };
}

/** Reads a list of display names under `key`; bad entries are dropped with an issue and at most `maxPeople` are kept. */
function readPeople(r: ObjectReader, key: string, required: boolean): string[] | undefined {
  const list = r.list(key, required);
  if (list === undefined) return undefined;
  const c = limits();
  const out: string[] = [];
  for (let i = 0; i < list.length; i++) {
    const v = list[i];
    let problem: ContractIssue['reason'];
    if (typeof v !== 'string') {
      problem = 'wrong-type';
    } else {
      const t = readDisplayText(v, { maxLength: c.personNameMaxLength });
      if (t.text !== undefined) {
        if (out.length >= c.maxPeople) {
          r.issues.push(issue('truncated', r.fieldPath(key), 'too-many', r.index));
          break;
        }
        out.push(t.text);
        continue;
      }
      problem = t.tooLong ? 'too-long' : 'empty';
    }
    r.issues.push(issue('field-dropped', `${r.fieldPath(key)}[${i}]`, problem, r.index));
  }
  return out;
}

function readAvailability(r: ObjectReader): Availability | undefined {
  const v = r.raw('availability');
  if (v === undefined) {
    r.failField('availability', 'missing-field');
    return undefined;
  }
  if (typeof v === 'string') {
    if (v === 'owned' || v === 'free') return v;
    r.failField('availability', 'unknown-value');
    return undefined;
  }
  const map = asJsonObject(v);
  if (map === undefined) {
    r.failField('availability', 'wrong-type');
    return undefined;
  }
  if (Object.hasOwn(map, 'price')) {
    r.failField('availability', 'unsupported-availability');
    return undefined;
  }
  if (!Object.hasOwn(map, 'credits')) {
    r.failField('availability', 'unknown-value');
    return undefined;
  }
  const raw = map['credits'];
  const credits = asExactInteger(raw);
  if (typeof raw !== 'number') r.failField('availability', 'wrong-type');
  else if (credits === undefined || credits < 1 || credits > limits().maxCredits) r.failField('availability', 'out-of-range');
  else return { credits };
  return undefined;
}

// ---- details and metadata -----------------------------------------------------------------------------

/** Validates the result of `getDetails`; with `expectedId`, details for another id are rejected (`id-mismatch`). */
export function validateDetails(json: unknown, context: ContractContext, expectedId?: string): ContractResult<BookDetails> {
  const reader = ObjectReader.of(json, '');
  if (reader === undefined) return reject('not-an-object', '');
  const details = readBookDetails(reader, context);
  const fatal = reader.fatal;
  if (details === undefined || fatal !== undefined) return reject(fatal?.reason ?? 'wrong-type', fatal?.path ?? '');
  if (expectedId !== undefined && details.id !== expectedId) return reject('id-mismatch', 'id');
  const log = new IssueLog();
  log.addAll(reader.issues);
  return log.accept(details);
}

/** Validates the result of `lookupMetadata`: a list of candidates, at most 10 kept, highest confidence first. */
export function validateMetadataResult(json: unknown, context: ContractContext): ContractResult<MetadataCandidate[]> {
  if (!Array.isArray(json)) return reject(json === undefined || json === null ? 'missing-field' : 'not-a-list', '');
  const log = new IssueLog();
  const seen = new Set<string>();
  const kept: MetadataCandidate[] = [];
  for (let i = 0; i < json.length; i++) {
    if (kept.length >= limits().maxMetadataCandidates) {
      log.add(issue('truncated', '', 'too-many', i));
      break;
    }
    const candidate = readListedItem(json[i], `[${i}]`, i, context, log, seen, readCandidate, (c) => c.id);
    if (candidate !== undefined) kept.push(candidate);
  }
  const order = kept.map((_, i) => i).sort((a, b) => (kept[b] as MetadataCandidate).confidence - (kept[a] as MetadataCandidate).confidence || a - b);
  return log.accept(order.map((i) => kept[i] as MetadataCandidate));
}

function readCandidate(r: ObjectReader, context: ContractContext): MetadataCandidate | undefined {
  const details = readBookDetails(r, context);
  const confidence = r.number('confidence', { min: 0, max: 1, required: true });
  if (details === undefined || confidence === undefined || r.fatal !== undefined) return undefined;
  return { ...details, confidence };
}

function readBookDetails(r: ObjectReader, context: ContractContext): BookDetails | undefined {
  const c = limits();
  const item = readBookItem(r, context);
  if (item === undefined) return undefined;
  const description = r.text('description', { maxLength: c.descriptionMaxLength, shape: 'multi-line', truncate: true });
  const publisher = r.text('publisher', { maxLength: c.publisherMaxLength });
  const releaseDate = readReleaseDate(r);
  const language = readLanguage(r);
  const series = readSeries(r);
  const chapters = readChapters(r);
  const sampleUrl = r.url('sampleUrl', { allowlist: context.allowlist });
  const sizeBytes = r.integer('sizeBytes');
  const acquireMethods = readAcquireMethods(r);
  return {
    ...item,
    ...(description === undefined ? {} : { description }),
    ...(publisher === undefined ? {} : { publisher }),
    ...(releaseDate === undefined ? {} : { releaseDate }),
    ...(language === undefined ? {} : { language }),
    ...(series === undefined ? {} : { series }),
    chapters,
    ...(sampleUrl === undefined ? {} : { sampleUrl }),
    ...(sizeBytes === undefined ? {} : { sizeBytes }),
    acquireMethods,
  };
}

function readReleaseDate(r: ObjectReader): string | undefined {
  const v = r.raw('releaseDate');
  if (v === undefined) return undefined;
  const date = typeof v === 'string' ? parseReleaseDate(v) : undefined;
  if (date === undefined) r.dropField('releaseDate', typeof v === 'string' ? 'invalid-date' : 'wrong-type');
  return date;
}

function readLanguage(r: ObjectReader): string | undefined {
  const v = r.raw('language');
  if (v === undefined) return undefined;
  const tag = typeof v === 'string' ? canonicalLanguageTag(v) : undefined;
  if (tag === undefined) r.dropField('language', typeof v === 'string' ? 'invalid-language' : 'wrong-type');
  return tag;
}

function readSeries(r: ObjectReader): BookDetails['series'] {
  const v = r.raw('series');
  if (v === undefined) return undefined;
  const s = ObjectReader.of(v, r.fieldPath('series'), r.index);
  if (s === undefined) {
    r.dropField('series', 'wrong-type');
    return undefined;
  }
  const c = limits();
  const name = s.text('name', { maxLength: c.seriesNameMaxLength, required: true });
  const position = s.number('position', { min: 0, max: c.maxSeriesPosition });
  if (name === undefined || s.fatal !== undefined) {
    r.dropField('series', s.fatal?.reason ?? 'missing-field');
    return undefined;
  }
  r.issues.push(...s.issues);
  return position === undefined ? { name } : { name, position };
}

/** The optional `chapters` list: one bad chapter drops the whole field (with an issue). Shared with download descriptors. */
function readChapters(r: ObjectReader): Chapter[] {
  const list = r.list('chapters');
  if (list === undefined) return [];
  const c = limits();
  if (list.length > c.maxChapters) {
    r.dropField('chapters', 'too-many');
    return [];
  }
  const out: Chapter[] = [];
  const extra: ContractIssue[] = [];
  for (let i = 0; i < list.length; i++) {
    const ch = ObjectReader.of(list[i], r.fieldPath(`chapters[${i}]`), r.index);
    if (ch === undefined) {
      r.dropField('chapters', 'not-an-object');
      return [];
    }
    const title = ch.text('title', { maxLength: c.chapterTitleMaxLength, required: true });
    const durationSeconds = ch.integer('durationSeconds', { max: c.maxDurationSeconds });
    if (title === undefined || ch.fatal !== undefined) {
      r.dropField('chapters', ch.fatal?.reason ?? 'missing-field');
      return [];
    }
    extra.push(...ch.issues);
    out.push(durationSeconds === undefined ? { title } : { title, durationSeconds });
  }
  r.issues.push(...extra);
  return out;
}

function readAcquireMethods(r: ObjectReader): ('free' | 'credit')[] {
  const list = r.list('acquireMethods');
  if (list === undefined) return [];
  const out: ('free' | 'credit')[] = [];
  const limit = Math.min(list.length, limits().maxAcquireMethods);
  for (let i = 0; i < limit; i++) {
    const v = list[i];
    if (v === 'free' || v === 'credit') {
      if (!out.includes(v)) out.push(v);
    } else {
      r.dropField(`acquireMethods[${i}]`, 'unknown-value');
    }
  }
  return out;
}

// ---- account, acquire --------------------------------------------------------------------------------

/** Validates the result of `getAccount`. */
export function validateAccountSummary(json: unknown): ContractResult<AccountSummary> {
  const r = ObjectReader.of(json, '');
  if (r === undefined) return reject('not-an-object', '');
  const signedIn = r.boolean('signedIn', true);
  if (signedIn === undefined) return reject(r.fatal?.reason ?? 'wrong-type', 'signedIn');
  if (!signedIn) return new IssueLog().accept({ signedIn: false });
  const displayName = r.text('displayName', { maxLength: limits().displayNameMaxLength });
  const creditBalance = r.integer('creditBalance');
  const ownedCount = r.integer('ownedCount');
  const log = new IssueLog();
  log.addAll(r.issues);
  return log.accept({
    signedIn: true,
    ...(displayName === undefined ? {} : { displayName }),
    ...(creditBalance === undefined ? {} : { creditBalance }),
    ...(ownedCount === undefined ? {} : { ownedCount }),
  });
}

/** Validates the result of `signIn`: nothing, or an account summary (the gateway's own rule). */
export function validateSignInResult(json: unknown): ContractResult<AccountSummary | null> {
  if (json === undefined || json === null) return new IssueLog().accept(null);
  return validateAccountSummary(json);
}

/** Validates the result of `acquire`: `{ status: "owned" | "pending" }`. */
export function validateAcquireResult(json: unknown): ContractResult<{ readonly status: 'owned' | 'pending' }> {
  const r = ObjectReader.of(json, '');
  if (r === undefined) return reject('not-an-object', '');
  const raw = r.raw('status');
  if (raw === undefined) return reject('missing-field', 'status');
  if (typeof raw !== 'string') return reject('wrong-type', 'status');
  if (raw === 'owned' || raw === 'pending') return new IssueLog().accept({ status: raw });
  return reject('unknown-value', 'status');
}

// ---- progress ----------------------------------------------------------------------------------------

/** Validates the result of `pullProgress`: a list of entries, at most 1000 kept. */
export function validateProgressPull(json: unknown, context: ContractContext): ContractResult<ProgressEntry[]> {
  if (!Array.isArray(json)) return reject(json === undefined || json === null ? 'missing-field' : 'not-a-list', '');
  const log = new IssueLog();
  const seen = new Set<string>();
  const kept: ProgressEntry[] = [];
  for (let i = 0; i < json.length; i++) {
    if (kept.length >= limits().maxProgressEntries) {
      log.add(issue('truncated', '', 'too-many', i));
      break;
    }
    const entry = readListedItem(json[i], `[${i}]`, i, context, log, seen, readProgressEntry, (e) => e.bookId);
    if (entry !== undefined) kept.push(entry);
  }
  return log.accept(kept);
}

function readProgressEntry(r: ObjectReader, context: ContractContext): ProgressEntry | undefined {
  const bookId = r.id('bookId');
  const positionSeconds = r.number('positionSeconds', { min: 0, max: limits().maxDurationSeconds, required: true });
  const finished = r.boolean('finished', true);
  const updatedAt = readTimestamp(r, 'updatedAt', context);
  if (r.fatal !== undefined || bookId === undefined || positionSeconds === undefined || finished === undefined || updatedAt === undefined) {
    return undefined;
  }
  return { bookId, positionSeconds, finished, updatedAt: isoTimestamp(updatedAt) };
}

function readTimestamp(r: ObjectReader, key: string, context: ContractContext): number | undefined {
  const v = r.raw(key);
  if (v === undefined) {
    r.failField(key, 'missing-field');
    return undefined;
  }
  if (typeof v !== 'string') {
    r.failField(key, 'wrong-type');
    return undefined;
  }
  const t = parseContractTimestamp(v);
  if (t === undefined) {
    r.failField(key, 'invalid-date');
    return undefined;
  }
  if (context.now !== undefined && t > context.now + limits().maxClockSkewMs) {
    r.failField(key, 'future-timestamp');
    return undefined;
  }
  return t;
}

/** Validates the result of `pushProgress`: `{ accepted }`, from 0 up to the number of entries pushed. */
export function validatePushResult(json: unknown, pushedCount: number): ContractResult<{ readonly accepted: number }> {
  const r = ObjectReader.of(json, '');
  if (r === undefined) return reject('not-an-object', '');
  const accepted = r.integer('accepted', { max: pushedCount, required: true });
  if (accepted === undefined) return reject(r.fatal?.reason ?? 'wrong-type', 'accepted');
  return new IssueLog().accept({ accepted });
}

// ---- download descriptors -----------------------------------------------------------------------------

const KEY_SCHEMES: Readonly<Record<string, { readonly keyLength: number; readonly ivLength: number; readonly tagLength: number }>> = {
  'aes-128-ctr': { keyLength: 16, ivLength: 16, tagLength: 0 },
  'aes-256-ctr': { keyLength: 32, ivLength: 16, tagLength: 0 },
  'aes-256-gcm': { keyLength: 32, ivLength: 12, tagLength: 16 },
};

/** Request headers a descriptor may not ask for (besides every `proxy-*` name). */
export const FORBIDDEN_DOWNLOAD_HEADERS: ReadonlySet<string> = new Set([
  'accept-encoding',
  'connection',
  'content-length',
  'expect',
  'host',
  'http2-settings',
  'if-match',
  'if-modified-since',
  'if-none-match',
  'if-range',
  'if-unmodified-since',
  'keep-alive',
  'range',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
]);

/** Validates the result of `getDownload`. All or nothing: every problem but a bad `chapters` list rejects it. */
export function validateDownloadDescriptor(json: unknown, context: ContractContext): ContractResult<DownloadDescriptor> {
  const rejectDescriptor = (reason: ContractIssue['reason'], path: string): ContractRejected => reject(reason, path, INVALID_DESCRIPTOR);
  const r = ObjectReader.of(json, '');
  if (r === undefined) return rejectDescriptor(json === undefined || json === null ? 'missing-field' : 'not-an-object', '');

  // The cipher decision comes first, so a custom scheme always reports `unsupported-cipher`.
  let key: ContentKey | undefined;
  const rawKey = r.raw('contentKey');
  if (rawKey !== undefined) {
    const out = readContentKey(rawKey);
    if (out.rejection !== undefined) return out.rejection;
    key = out.key;
  }

  const rawFiles = r.raw('files');
  if (rawFiles === undefined) return rejectDescriptor('missing-field', 'files');
  if (!Array.isArray(rawFiles)) return rejectDescriptor('not-a-list', 'files');
  if (rawFiles.length === 0) return rejectDescriptor('empty', 'files');
  const c = limits();
  if (rawFiles.length > c.maxDownloadFiles) return rejectDescriptor('too-many', 'files');
  const files: DownloadFile[] = [];
  const urls = new Set<string>();
  let total = 0;
  for (let i = 0; i < rawFiles.length; i++) {
    const f = ObjectReader.of(rawFiles[i], `files[${i}]`, i);
    if (f === undefined) return rejectDescriptor('not-an-object', `files[${i}]`);
    const file = readDownloadFile(f, context, key);
    const fatal = f.fatal ?? f.issues[0];
    if (file === undefined || fatal !== undefined) return rejectDescriptor(fatal?.reason ?? 'wrong-type', fatal?.path ?? `files[${i}]`);
    if (urls.has(file.url)) return rejectDescriptor('duplicate-id', `files[${i}].url`);
    urls.add(file.url);
    total += file.sizeBytes;
    if (total > c.maxDownloadBytes) return rejectDescriptor('out-of-range', `files[${i}].sizeBytes`);
    files.push(file);
  }

  let expiresAt: number | undefined;
  const rawExpiry = r.raw('expiresAt');
  if (rawExpiry !== undefined) {
    if (typeof rawExpiry !== 'string') return rejectDescriptor('wrong-type', 'expiresAt');
    expiresAt = parseContractTimestamp(rawExpiry);
    if (expiresAt === undefined) return rejectDescriptor('invalid-date', 'expiresAt');
  }

  const chapters = readChapters(r);
  const log = new IssueLog();
  log.addAll(r.issues);
  return log.accept({
    files,
    chapters,
    ...(key === undefined
      ? {}
      : { contentKey: { scheme: key.scheme, key: key.key, ...(key.iv === undefined ? {} : { iv: key.iv }), perFile: key.perFile } }),
    ...(expiresAt === undefined ? {} : { expiresAt: isoTimestamp(expiresAt) }),
  });
}

interface ContentKey {
  readonly scheme: string;
  readonly key: string;
  readonly iv: string | undefined;
  readonly perFile: boolean;
}

type KeyOutcome = { readonly key: ContentKey; readonly rejection?: undefined } | { readonly key?: undefined; readonly rejection: ContractRejected };

function readContentKey(raw: unknown): KeyOutcome {
  const fail = (reason: ContractIssue['reason'], path: string, fault: typeof INVALID_DESCRIPTOR | typeof UNSUPPORTED_CIPHER = INVALID_DESCRIPTOR): KeyOutcome => ({
    rejection: reject(reason, path, fault),
  });
  const k = ObjectReader.of(raw, 'contentKey');
  if (k === undefined) return fail('not-an-object', 'contentKey');

  const rawScheme = k.raw('scheme');
  const scheme = typeof rawScheme === 'string' && Object.hasOwn(KEY_SCHEMES, rawScheme) ? (KEY_SCHEMES[rawScheme] as { keyLength: number; ivLength: number }) : undefined;
  if (scheme === undefined) {
    return fail(
      rawScheme === undefined ? 'missing-field' : typeof rawScheme === 'string' ? 'unknown-value' : 'wrong-type',
      'contentKey.scheme',
      UNSUPPORTED_CIPHER,
    );
  }

  const rawPerFile = k.raw('perFile');
  if (rawPerFile !== undefined && typeof rawPerFile !== 'boolean') return fail('wrong-type', 'contentKey.perFile');
  const perFile = rawPerFile === true;

  const keyBytes = bytesField(k.raw('key'), scheme.keyLength);
  if (keyBytes.reason !== undefined) return fail(keyBytes.reason, 'contentKey.key');

  let iv: string | undefined;
  const rawIv = k.raw('iv');
  if (perFile) {
    if (rawIv !== undefined) return fail('unexpected-field', 'contentKey.iv');
  } else {
    const ivBytes = bytesField(rawIv, scheme.ivLength);
    if (ivBytes.reason !== undefined) return fail(ivBytes.reason, 'contentKey.iv');
    iv = ivBytes.text;
  }
  return { key: { scheme: rawScheme as string, key: keyBytes.text as string, iv, perFile } };
}

interface BytesOutcome {
  readonly text?: string;
  readonly reason?: ContractIssue['reason'];
}

function bytesField(value: unknown, length: number): BytesOutcome {
  if (value === undefined) return { reason: 'missing-field' };
  if (typeof value !== 'string') return { reason: 'wrong-type' };
  return decodeContentKeyBytes(value, length);
}

const BASE64_TEXT = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/;

/**
 * Checks `text` as canonical, padded, standard-alphabet base64 of exactly `length` bytes: `too-long` beyond 64
 * characters, `invalid-encoding` for any other alphabet, padding, whitespace or non-zero trailing bits,
 * `out-of-range` for a valid encoding of another length. Returns the text itself (canonical form is unique).
 */
export function decodeContentKeyBytes(text: string, length: number): BytesOutcome {
  if (text.length > limits().maxBase64Chars) return { reason: 'too-long' };
  if (!BASE64_TEXT.test(text)) return { reason: 'invalid-encoding' };
  const bytes = Buffer.from(text, 'base64');
  if (bytes.toString('base64') !== text) return { reason: 'invalid-encoding' };
  if (bytes.length !== length) return { reason: 'out-of-range' };
  return { text };
}

function readDownloadFile(f: ObjectReader, context: ContractContext, key: ContentKey | undefined): DownloadFile | undefined {
  const c = limits();
  const url = f.url('url', { allowlist: context.allowlist, required: true });
  const tag = key === undefined ? 0 : ((KEY_SCHEMES[key.scheme] as { tagLength: number }).tagLength);
  const sizeBytes = f.integer('sizeBytes', { min: 1 + tag, max: c.maxDownloadBytes, required: true });
  const mimeType = readMimeType(f);
  const sha256 = readSha256(f);
  const headers = readDownloadHeaders(f);
  const iv = readFileIv(f, key);
  if (f.fatal !== undefined || url === undefined || sizeBytes === undefined || mimeType === undefined || headers === undefined) return undefined;
  return { url, sizeBytes, mimeType, ...(sha256 === undefined ? {} : { sha256 }), headers, ...(iv === undefined ? {} : { iv }) };
}

const TOKEN_NAME = /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/;
const MIME_TYPE = /^[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*\/[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*$/;
const HEADER_VALUE = /^[\x21-\x7e](?:[\x20-\x7e]*[\x21-\x7e])?$/;
const SHA256_HEX = /^[0-9A-Fa-f]{64}$/;

function readMimeType(f: ObjectReader): string | undefined {
  const v = f.raw('mimeType');
  if (v === undefined) return void f.failField('mimeType', 'missing-field');
  if (typeof v !== 'string') return void f.failField('mimeType', 'wrong-type');
  if (v.length > limits().mimeTypeMaxLength) return void f.failField('mimeType', 'too-long');
  if (!MIME_TYPE.test(v)) return void f.failField('mimeType', 'unknown-value');
  return v.toLowerCase();
}

function readSha256(f: ObjectReader): string | undefined {
  const v = f.raw('sha256');
  if (v === undefined) return undefined;
  if (typeof v !== 'string') return void f.failField('sha256', 'wrong-type');
  if (v.length !== 64 || !SHA256_HEX.test(v)) return void f.failField('sha256', 'invalid-encoding');
  return v.toLowerCase();
}

/** The validated headers (empty when absent), or undefined after a failure; shared with the text descriptor. */
function readDownloadHeaders(f: ObjectReader): Record<string, string> | undefined {
  const v = f.raw('headers');
  if (v === undefined) return {};
  const map = asJsonObject(v);
  if (map === undefined) return void f.failField('headers', 'wrong-type');
  const entries = Object.entries(map);
  if (entries.length > limits().maxDownloadHeaders) return void f.failField('headers', 'too-many');
  const out: Record<string, string> = {};
  let j = 0;
  for (const [name, value] of entries) {
    const path = `headers[${j}]`;
    j++;
    const problem = headerProblem(name, value);
    if (problem !== undefined) return void f.failField(path, problem);
    const lower = name.toLowerCase();
    if (Object.hasOwn(out, lower)) return void f.failField(path, 'duplicate-id');
    out[lower] = value as string;
  }
  return out;
}

function headerProblem(name: string, value: unknown): ContractIssue['reason'] | undefined {
  const c = limits();
  if (name === '') return 'empty';
  if (name.length > c.downloadHeaderNameMaxLength) return 'too-long';
  if (!TOKEN_NAME.test(name)) return 'invalid-encoding';
  const lower = name.toLowerCase();
  if (FORBIDDEN_DOWNLOAD_HEADERS.has(lower) || lower.startsWith('proxy-')) return 'forbidden-header';
  if (value === undefined || value === null) return 'missing-field';
  if (typeof value !== 'string') return 'wrong-type';
  if (value === '') return 'empty';
  if (value.length > c.downloadHeaderValueMaxLength) return 'too-long';
  if (!HEADER_VALUE.test(value)) return 'invalid-encoding';
  return undefined;
}

function readFileIv(f: ObjectReader, key: ContentKey | undefined): string | undefined {
  const v = f.raw('iv');
  if (key === undefined || !key.perFile) {
    if (v !== undefined) f.failField('iv', 'unexpected-field');
    return undefined;
  }
  const out = bytesField(v, (KEY_SCHEMES[key.scheme] as { ivLength: number }).ivLength);
  if (out.reason !== undefined) return void f.failField('iv', out.reason);
  return out.text;
}

// ---- texts -------------------------------------------------------------------------------------------

const TEXT_FORMATS = ['epub', 'mobi', 'txt'] as const;
const textFormat = (v: string): (typeof TEXT_FORMATS)[number] | undefined => TEXT_FORMATS.find((f) => f === v);

/** Validates the result of `searchTexts`. */
export function validateTextSearchResult(json: unknown, context: ContractContext): ContractResult<TextSearchPage> {
  const root = ObjectReader.of(json, '');
  if (root === undefined) return reject('not-an-object', '');
  const rawItems = root.list('items', true);
  if (rawItems === undefined) return reject(root.fatal?.reason ?? 'not-a-list', 'items');
  const log = new IssueLog();
  const nextPage = readPageToken(root.raw('nextPage'), log);
  const items: TextItem[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < rawItems.length; i++) {
    if (items.length >= limits().maxTextSearchItems) {
      log.add(issue('truncated', 'items', 'too-many', i));
      break;
    }
    const item = readListedItem(rawItems[i], `items[${i}]`, i, context, log, seen, readTextItem, (x) => x.id);
    if (item !== undefined) items.push(item);
  }
  return log.accept(nextPage === undefined ? { items } : { items, nextPage });
}

function readTextItem(r: ObjectReader): TextItem | undefined {
  const id = r.id('id');
  const title = r.text('title', { maxLength: limits().titleMaxLength, required: true });
  const authors = readPeople(r, 'authors', true);
  const language = readLanguage(r);
  for (const key of ['availability', 'price']) {
    if (r.raw(key) !== undefined) r.failField(key, 'unsupported-availability');
  }
  const formats = readTextFormats(r);
  if (r.fatal !== undefined || id === undefined || title === undefined || authors === undefined || formats === undefined) return undefined;
  return { id, title, authors, ...(language === undefined ? {} : { language }), formats };
}

function readTextFormats(r: ObjectReader): TextFormatOffer[] | undefined {
  const list = r.list('formats', true);
  if (list === undefined) return undefined;
  const c = limits();
  const out: TextFormatOffer[] = [];
  const seen = new Set<string>();
  for (let j = 0; j < list.length; j++) {
    const path = `${r.fieldPath('formats')}[${j}]`;
    if (j >= c.maxTextFormatEntries) {
      r.issues.push(issue('truncated', r.fieldPath('formats'), 'too-many', r.index));
      break;
    }
    const entry = ObjectReader.of(list[j], path, r.index);
    let problem: ContractIssue['reason'] | undefined;
    let format: (typeof TEXT_FORMATS)[number] | undefined;
    if (entry === undefined) {
      problem = 'not-an-object';
    } else {
      const raw = entry.raw('format');
      if (raw === undefined) problem = 'missing-field';
      else if (typeof raw !== 'string') problem = 'wrong-type';
      else {
        format = textFormat(raw);
        if (format === undefined) problem = 'unknown-value';
        else if (seen.has(format)) problem = 'duplicate-id';
        else seen.add(format);
      }
    }
    if (problem !== undefined || entry === undefined || format === undefined) {
      r.issues.push(issue('field-dropped', path, problem ?? 'wrong-type', r.index));
      continue;
    }
    const sizeBytes = entry.integer('sizeBytes');
    const label = entry.text('label', { maxLength: c.textFormatLabelMaxLength });
    r.issues.push(...entry.issues);
    out.push({ format, ...(sizeBytes === undefined ? {} : { sizeBytes }), ...(label === undefined ? {} : { label }) });
  }
  if (out.length === 0) return void r.failField('formats', 'empty');
  return out;
}

/** Validates the result of `getTextDownload`; with `requested`, another format is rejected (`format-mismatch`). */
export function validateTextDownloadDescriptor(
  json: unknown,
  context: ContractContext,
  requested?: 'epub' | 'mobi' | 'txt',
): ContractResult<TextDownloadDescriptor> {
  const rejectDescriptor = (reason: ContractIssue['reason'], path: string): ContractRejected => reject(reason, path, INVALID_DESCRIPTOR);
  const r = ObjectReader.of(json, '');
  if (r === undefined) return rejectDescriptor(json === undefined || json === null ? 'missing-field' : 'not-an-object', '');
  if (r.raw('contentKey') !== undefined) return rejectDescriptor('content-key-not-allowed', 'contentKey');
  const rawFiles = r.raw('files');
  if (rawFiles !== undefined) return rejectDescriptor(Array.isArray(rawFiles) && rawFiles.length > 1 ? 'too-many' : 'unexpected-field', 'files');

  const rawFile = r.raw('file');
  if (rawFile === undefined) return rejectDescriptor('missing-field', 'file');
  const f = ObjectReader.of(rawFile, 'file');
  if (f === undefined) return rejectDescriptor('not-an-object', 'file');
  const url = f.url('url', { allowlist: context.allowlist, required: true });
  const sizeBytes = f.integer('sizeBytes', { min: 1, max: limits().maxTextDownloadBytes });
  const sha256 = readSha256(f);
  const headers = readDownloadHeaders(f);
  const problem = f.fatal ?? f.issues[0];
  if (f.fatal !== undefined || url === undefined || headers === undefined || problem !== undefined) {
    return rejectDescriptor(problem?.reason ?? 'wrong-type', problem?.path ?? 'file');
  }

  const rawFormat = r.raw('format');
  if (rawFormat === undefined) return rejectDescriptor('missing-field', 'format');
  if (typeof rawFormat !== 'string') return rejectDescriptor('wrong-type', 'format');
  const format = textFormat(rawFormat);
  if (format === undefined) return rejectDescriptor('unknown-value', 'format');
  if (requested !== undefined && format !== requested) return rejectDescriptor('format-mismatch', 'format');

  let expiresAt: number | undefined;
  const rawExpiry = r.raw('expiresAt');
  if (rawExpiry !== undefined) {
    if (typeof rawExpiry !== 'string') return rejectDescriptor('wrong-type', 'expiresAt');
    expiresAt = parseContractTimestamp(rawExpiry);
    if (expiresAt === undefined) return rejectDescriptor('invalid-date', 'expiresAt');
  }
  return new IssueLog().accept({
    file: { url, ...(sizeBytes === undefined ? {} : { sizeBytes }), ...(sha256 === undefined ? {} : { sha256 }), headers },
    format,
    ...(expiresAt === undefined ? {} : { expiresAt: isoTimestamp(expiresAt) }),
  });
}
