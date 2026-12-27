// The mock host's request log: one entry for every request a plugin
// makes through `host.fetch`, as the app's request log writes it
// (packages/golpo_plugin_host/lib/src/logging/request_log.dart documents the entry: field names, stages, causes).
// An author reads one language in the app's activity log and in the output of `golpo-plugin test`; the words of
// this file are held equal to the app's by test/request-log-words.test.ts.
//
// What an entry is made of:
//
//   - one entry per `host.fetch`, one more for every redirect hop the mock host follows (`hop` counts from 1 for
//     the first redirect target), and one for a request that was refused before anything was sent (a host that is
//     missing from `permissions.network`, an address that cannot be used, a port other than 443);
//   - a request that no fixture answers has the cause `no-fixture` (the harness's own word, the app has no fixtures)
//     and names the nearest fixture and what differs, when there is one that differs only in query, method, a
//     pinned header or the body;
//   - secrets never appear: declared and learned secrets, the Authorization and Cookie values the plugin sent,
//     secret-named parameters and user info of an address are replaced by `[REDACTED]`, as in logs and in recorded
//     fixtures.
//
// There is no `ms` field: the harness has no real time, and a number made up would mislead. There is no `count`
// either: equal requests in a row stay separate entries here. Headers and bodies are not kept (the app's detailed
// log is a switch of the app).
import type { Redactor} from './redact.js';
import { redactQuery } from './redact.js';
import type { Clock } from './clock.js';

/** The `v` field: the version of the entry's shape. */
export const REQUEST_ENTRY_VERSION = 1 as const;

/** What a request was made for (the app's `RequestPurpose`; the harness only makes `fetch`). */
export const REQUEST_PURPOSES = ['fetch', 'sign-in', 'cover', 'sample', 'download', 'text'] as const;
export type RequestPurpose = (typeof REQUEST_PURPOSES)[number];

/** Where a failed request ended (the app's `RequestStage`). */
export const REQUEST_STAGES = ['refused', 'queue', 'lookup', 'connect', 'tls', 'waiting', 'reading', 'size', 'cancelled'] as const;
export type RequestStage = (typeof REQUEST_STAGES)[number];

/** The stages at which nothing of the request had left the device (the app's `RequestStage.nothingSent`). */
const NOTHING_SENT: ReadonlySet<string> = new Set(['refused', 'queue', 'lookup', 'connect', 'tls']);

/** The `cause` words the app names itself (the app's `RequestCause`); a cause may also be the `reason` the plugin got. */
export const REQUEST_CAUSES = {
  hostNotInManifest: 'host-not-in-manifest',
  badAddress: 'bad-address',
  portNotAllowed: 'port-not-allowed',
  notAnImage: 'not-an-image',
  unexpectedStatus: 'unexpected-status',
} as const;

/** The cause of a request that no fixture answers. Only the harness has it. */
export const NO_FIXTURE_CAUSE = 'no-fixture';

/** The names of the fields of an entry as the app documents them, in its order, that this harness writes. */
export const REQUEST_ENTRY_FIELDS = [
  'kind',
  'v',
  'purpose',
  'method',
  'url',
  'hop',
  'status',
  'contentType',
  'sent',
  'received',
  'stage',
  'cause',
  'detail',
] as const;

/** The app's limit on an address in an entry (`maxRequestLogAddressChars`). */
export const REQUEST_LOG_ADDRESS_CHARS = 1000;

/** The app's bound on request entries per plugin (`maxRequestLogEntriesPerPlugin`): the oldest are dropped. */
export const REQUEST_LOG_MAX_ENTRIES = 500;

/** The app's limit on the explanation in an entry (`maxRequestLogDetailChars`). */
export const REQUEST_LOG_DETAIL_CHARS = 300;

/** The fixture that came closest to a request that no fixture answers. */
export interface NearestFixture {
  /** `GET https://example.org/search?q=cats`, secrets removed. */
  readonly request: string;
  /** Where the fixture is from (its file). */
  readonly source: string;
  /** What differs, one sentence each: `query parameters ... are not ...`, `method GET is not POST`. */
  readonly differences: readonly string[];
}

/** One request a plugin made, as the mock host saw it. Secrets are already removed. */
export interface MockRequestEntry {
  /** Always `request`. */
  readonly kind: 'request';
  /** The version of this shape. */
  readonly v: 1;
  /** The place of the entry among the requests of this host, from 1; it grows when older entries are dropped. */
  readonly seq: number;
  readonly purpose: RequestPurpose;
  readonly method: string;
  /** The address, redacted, without user info and fragment. */
  readonly url: string;
  /** 1 for the first redirect target, 2 for the next, ...; absent for the request the plugin made itself. */
  readonly hop?: number;
  /** The status of the answer, when one arrived (a fixture's, in the harness). */
  readonly status?: number;
  readonly contentType?: string;
  /** Bytes of the request body that left the device: 0 when the request was stopped before it was sent. */
  readonly sent: number;
  /** Bytes of the answer's body. */
  readonly received: number;
  /** Only on failure, where it ended. */
  readonly stage?: RequestStage;
  /** Only on failure: a word of the app's `RequestCause`, `no-fixture`, or the `reason` the plugin got. */
  readonly cause?: string;
  /** The explanation, a sentence. */
  readonly detail?: string;
  /** Only for `no-fixture`, and only when a fixture differs from the request in query, method, a pinned header or the body. */
  readonly nearestFixture?: NearestFixture;
  /** `info`: answered, `warn`: status 400 and up, `error`: failed. */
  readonly level: 'info' | 'warn' | 'error';
  /** A readable line made from the fields, as the app shows it (without a duration). */
  readonly message: string;
  /** The mock clock's time when the host noted it (epoch milliseconds). */
  readonly time: number;
}

/** What the mock fetch tells the log about one request; the log redacts and completes it. */
export interface RequestFacts {
  readonly purpose?: RequestPurpose;
  readonly method: string;
  readonly url: string;
  readonly hop?: number;
  readonly status?: number;
  readonly contentType?: string;
  readonly sent?: number;
  readonly received?: number;
  readonly stage?: RequestStage;
  readonly cause?: string;
  readonly detail?: string;
  readonly nearestFixture?: NearestFixture;
}

/** `1,200`. */
function grouped(n: number): string {
  return String(n).replace(/\B(?=(\d{3})+$)/g, ',');
}

/** The line of an entry, as the app's `requestMessageOf` writes it, without a duration. */
export function requestMessage(
  e: Pick<MockRequestEntry, 'hop' | 'method' | 'url' | 'status' | 'received' | 'stage'> & { readonly detail?: string | undefined },
): string {
  let out = '';
  if (e.hop !== undefined && e.hop > 0) out += `Redirect ${e.hop}: `;
  out += `${e.method} ${e.url}`;
  if (e.status !== undefined || e.received > 0) {
    if (e.status !== undefined) out += `, status ${e.status}`;
    out += `, ${grouped(e.received)} bytes`;
  } else if (e.stage !== undefined && NOTHING_SENT.has(e.stage)) out += ', nothing was sent';
  else if (e.stage !== undefined) out += ', no answer';
  if (e.detail !== undefined) out += `. ${e.detail}`;
  return out;
}

/** Control characters and hidden marks out of a text that goes into the log (as the app cleans an address). */
function clean(text: string): string {
  return text.replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/g, ' ');
}

function cut(text: string, max: number): string {
  return text.length > max ? `${text.substring(0, max - 1)}…` : text;
}

/**
 * An address as an entry shows it: user info and fragment gone, token-like parameters hidden, then every secret
 * `redactor` knows, and only then cut, so no secret is cut in half.
 */
export function redactedAddress(address: string, redactor: Redactor, scrub: (text: string) => string = (t) => t): string {
  let text = clean(address);
  const hash = text.indexOf('#');
  if (hash >= 0) text = text.substring(0, hash);
  text = text.replace(/^([A-Za-z][A-Za-z0-9+.-]*:\/\/)[^/?#]*@/, '$1');
  const question = text.indexOf('?');
  if (question >= 0) text = `${text.substring(0, question + 1)}${redactQuery(text.substring(question + 1), redactor)}`;
  text = scrub(redactor.scrub(text));
  return text.length > REQUEST_LOG_ADDRESS_CHARS ? `${text.substring(0, REQUEST_LOG_ADDRESS_CHARS - 1)}…` : text;
}

/**
 * The requests of one mock host, oldest first. An author's own test reads them from `host.requestLog`:
 *
 * ```ts
 * const missing = host.requestLog.entries.filter((e) => e.cause === 'no-fixture');
 * expect(missing).toEqual([]);
 * ```
 */
export class MockRequestLog {
  private readonly clock: Clock;
  private readonly redact: (text: string) => string;
  private readonly kept: MockRequestEntry[] = [];
  private seq = 0;

  /**
   * @param options.clock the host's clock (the time of an entry).
   * @param options.redact removes the secrets the host has learned (its log's redaction); applied when an entry
   *   is made and again when entries are read, for a secret that was learned after the request.
   */
  constructor(options: { clock: Clock; redact?: (text: string) => string }) {
    this.clock = options.clock;
    this.redact = options.redact ?? ((t) => t);
  }

  /** Every kept entry, oldest first, secrets removed (at most 500: the app's bound; the oldest are dropped). */
  get entries(): readonly MockRequestEntry[] {
    return this.kept.map((e) => this.again(e));
  }

  /** How many entries are kept. */
  get length(): number {
    return this.kept.length;
  }

  /** The `seq` of the newest entry, 0 before any. */
  get lastSeq(): number {
    return this.seq;
  }

  /** The kept entries with a `seq` above `seq`, oldest first: what one call did, when `seq` was `lastSeq` before it. */
  after(seq: number): readonly MockRequestEntry[] {
    return this.entries.filter((e) => e.seq > seq);
  }

  /** The kept entries as the lines the app's activity log shows, `[level] message`, with `[stage: cause]` on a failed one. */
  lines(): string[] {
    return this.entries.map(requestLine);
  }

  /** Forgets every entry. */
  clear(): void {
    this.kept.length = 0;
  }

  /** Keeps an entry for the facts. The mock fetch calls this; nothing here throws. */
  add(facts: RequestFacts, redactor: Redactor): MockRequestEntry {
    const text = (t: string): string => this.redact(redactor.scrub(clean(t)));
    const received = facts.received ?? 0;
    const stage = facts.stage;
    const nothingSent = stage !== undefined && NOTHING_SENT.has(stage);
    const base = {
      kind: 'request' as const,
      v: REQUEST_ENTRY_VERSION,
      seq: ++this.seq,
      purpose: facts.purpose ?? 'fetch',
      method: clean(facts.method),
      url: redactedAddress(facts.url, redactor, this.redact),
      ...(facts.hop === undefined ? {} : { hop: facts.hop }),
      ...(facts.status === undefined ? {} : { status: facts.status }),
      ...(facts.contentType === undefined ? {} : { contentType: text(facts.contentType) }),
      sent: nothingSent ? 0 : (facts.sent ?? 0),
      received,
      ...(stage === undefined ? {} : { stage }),
      ...(facts.cause === undefined ? {} : { cause: text(facts.cause) }),
      ...(facts.detail === undefined ? {} : { detail: cut(text(facts.detail), REQUEST_LOG_DETAIL_CHARS) }),
      ...(facts.nearestFixture === undefined
        ? {}
        : {
            nearestFixture: {
              request: text(facts.nearestFixture.request),
              source: facts.nearestFixture.source,
              differences: facts.nearestFixture.differences.map(text),
            },
          }),
    };
    const level: MockRequestEntry['level'] = stage !== undefined && stage !== 'cancelled' ? 'error' : (facts.status ?? 0) >= 400 ? 'warn' : 'info';
    const entry: MockRequestEntry = { ...base, level, message: requestMessage(base), time: this.clock.now() };
    this.kept.push(entry);
    if (this.kept.length > REQUEST_LOG_MAX_ENTRIES) this.kept.splice(0, this.kept.length - REQUEST_LOG_MAX_ENTRIES);
    return entry;
  }

  /** The entry with secrets learned since removed from its texts. */
  private again(e: MockRequestEntry): MockRequestEntry {
    const url = this.redact(e.url);
    const detail = e.detail === undefined ? undefined : this.redact(e.detail);
    if (url === e.url && detail === e.detail && e.nearestFixture === undefined) return e;
    const next = {
      ...e,
      url,
      ...(detail === undefined ? {} : { detail }),
      ...(e.nearestFixture === undefined
        ? {}
        : { nearestFixture: { ...e.nearestFixture, request: this.redact(e.nearestFixture.request), differences: e.nearestFixture.differences.map(this.redact) } }),
    };
    return { ...next, message: requestMessage(next) };
  }
}

/** `[level] message`, and `[stage: cause]` after it on a failed request. */
export function requestLine(e: MockRequestEntry): string {
  const why = e.stage === undefined ? '' : ` [${e.stage}${e.cause === undefined ? '' : `: ${e.cause}`}]`;
  return `[${e.level}] ${e.message}${why}`;
}
