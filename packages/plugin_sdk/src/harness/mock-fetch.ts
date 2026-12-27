// The mock host's `fetch`:
// `host.fetch` for the local harness. By default it never touches the network:
// requests are answered from recorded fixtures (fixtures.ts). It applies the
// app's request rules first, in the app's order and with the app's error codes
// and reasons, so a request the app would refuse is refused here before any
// fixture is looked at:
//
//   plugin_fetch_service.dart `_parse`  arguments, option names, method, header
//                                       values and count, User-Agent, body, responseType
//   secure_http_client.dart `_send`     method token, header names and values,
//                                       header totals, no body on GET/HEAD,
//                                       first URL (https, allowlist, port 443),
//                                       redirects (limit, Location, method and
//                                       header rules, re-check of every target)
//   plugin_fetch_service.dart `_result` response shape, text/json/bytes, limits
//
// What is not simulated (offline, so nothing to resolve or connect to): address
// vetting (vectors `addressCases`), TLS, the 20 s deadline and the six-request
// concurrency limit (a fixture can simulate `timeout`), gzip framing, and the
// plugin's cookie jar (`Set-Cookie` is dropped from
// responses as in the app, and no cookie is added to requests).
//
// ## Matching
//
// A request matches a fixture when the method is equal, the host and path are
// equal, the query parameters are equal as a multiset (order does not matter),
// every header the fixture lists is present with that value (a fixture lists
// only what its author wanted to pin: record mode writes the headers the plugin
// sent, not the host's own) and, when the fixture has a `body`, the body is
// equal (JSON bodies by value, forms as a multiset of fields). `[REDACTED]`
// in a fixture stands for any value, so a fixture recorded with secrets removed
// still matches. Among matching fixtures the first not yet used answers; once
// all are used the last answers every further request (so repeated requests
// work, and a sequence of fixtures for one request plays in file order).
//
// ## Unmatched requests
//
// The plugin's promise rejects with `plugin-fault` reason `no-fixture` (the app
// has no such reason: the app would have made a request), the request is listed
// in `unmatched`, and `assertNoUnmatched()` throws UnmatchedRequestError with a
// diagnostic (request with secrets redacted, the closest fixtures and why each
// did not match), so a test fails even when the plugin swallows the rejection.
// No network connection is ever attempted in replay mode.
//
// ## Record mode
//
// Enabled only by passing the `record` option (to `MockHost`; `golpo-plugin test` has no
// record flag, and `recordModeRequested` only reads `GOLPO_RECORD=1` for a script that wants it) and refused when `CI` is set unless
// the caller allows it (a scheduled re-recording job does; set
// `GOLPO_RECORD_ALLOW_CI=1`). Every request goes through the same checks, then to
// the real server (redirects followed by this module hop by hop under the
// app's rules, never off the allowlist, https only), and each hop is written as
// a fixture with secrets removed (redact.ts). The default transport
// (vetted-transport.ts) applies the app's address rule: every address
// the name resolves to must be public, and the socket connects only to a vetted
// address, so plugin code cannot reach the author's loopback or local network
// through an allowlisted name. A caller-supplied `transport` replaces it (tests
// use a loopback server that way).
import { Buffer } from 'node:buffer';
import { ANY_HOST, DomainAllowlist } from '../manifest/allowlist.js';
import { normalizeHostName } from '../manifest/host-name.js';
import { getLimits, type Limits } from '../policy/limits.js';
import { HostCallRejection } from './engine.js';
import { checkFirstUrl, checkRedirectTarget, matchPath, parsePairs, parseUrlShape, type RequestUrl } from './fetch-url.js';
import {
  type BodySpec,
  type FailureReason,
  type Fixture,
  type FixtureRequest,
  type FixtureResponse,
  fixtureFileName,
  loadFixtureDir,
  writeFixtureFile,
} from './fixtures.js';
import { MockClock } from './clock.js';
import { isSecretHeader, isSecretName, REDACTED, Redactor, redactQuery } from './redact.js';
import { MockRequestLog, NO_FIXTURE_CAUSE, REQUEST_CAUSES, type NearestFixture, type RequestFacts, type RequestStage } from './request-log.js';
import { vettedTransport } from './vetted-transport.js';

/** The host members this module answers (`HarnessEngineOptions.hostMembers`). */
export const MOCK_FETCH_MEMBERS: readonly string[] = ['fetch'];

// ---- the app's constants (secure_http_client.dart, not limits: HTTP vocabulary) ----------------

/** Headers the host owns; a plugin's are removed silently (`hostOwnedHeaders`). */
const HOST_OWNED_HEADERS: ReadonlySet<string> = new Set([
  'accept-encoding',
  'connection',
  'content-length',
  'expect',
  'host',
  'http2-settings',
  'keep-alive',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
]);
/** The only plugin headers that follow a redirect to another host (`crossOriginHeaders`); every other one is dropped. */
const CROSS_ORIGIN_HEADERS: ReadonlySet<string> = new Set([
  'accept',
  'accept-language',
  'if-match',
  'if-modified-since',
  'if-none-match',
  'if-range',
  'if-unmodified-since',
  'range',
  'user-agent',
]);
const BODY_HEADERS: ReadonlySet<string> = new Set(['content-encoding', 'content-language', 'content-location', 'content-type']);
const ALLOWED_METHODS: ReadonlySet<string> = new Set(['DELETE', 'GET', 'HEAD', 'OPTIONS', 'PATCH', 'POST', 'PUT']);
const REDIRECT_STATUSES: ReadonlySet<number> = new Set([301, 302, 303, 307, 308]);
const NO_BODY_STATUSES: ReadonlySet<number> = new Set([204, 205, 304]);
const TOKEN = /^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$/;
const HEADER_VALUE = /^[\t\x20-\x7E]*$/;
const OPTION_NAMES: ReadonlySet<string> = new Set(['method', 'headers', 'body', 'responseType']);

const MESSAGES: Readonly<Record<string, string>> = {
  'insecure-scheme': 'Only https URLs can be fetched',
  'domain-not-allowed': "The URL is not on this plugin's network allowlist",
  'response-too-large': 'The response is larger than allowed',
  'too-many-redirects': 'Too many redirects',
  'dns-failed': 'The host name could not be resolved',
  'connect-failed': 'Could not connect to the host',
  'tls-failed': 'The secure connection failed',
  timeout: 'The request timed out',
  'protocol-error': 'The server sent an invalid response',
  offline: 'The device has no connection',
  'invalid-json': 'The response is not valid JSON',
  'invalid-request': 'The request is not valid',
};

/** A failed `host.fetch`, with the app's error `code` (`network` or `plugin-fault`) and `reason`. */
export class FetchFailure extends Error {
  override readonly name = 'FetchFailure';
  readonly code: string;
  readonly reason: string;

  constructor(code: string, reason: string, message?: string) {
    super(message ?? MESSAGES[reason] ?? reason);
    this.code = code;
    this.reason = reason;
  }

  /** What the harness engine rejects the plugin's promise with. */
  toRejection(): HostCallRejection {
    return new HostCallRejection({ code: this.code, reason: this.reason, message: this.message });
  }
}

const network = (reason: string): FetchFailure => new FetchFailure('network', reason);
const invalid = (why: string): FetchFailure => new FetchFailure('plugin-fault', 'invalid-request', `host.fetch: ${why}`);

/** A request that no fixture matches, with the author's diagnostic. */
export interface UnmatchedRequest {
  /** `GET https://example.org/x?token=[REDACTED]`: method and URL with secrets removed. */
  readonly request: string;
  readonly diagnostic: string;
}

/** Thrown by `assertNoUnmatched()`: the plugin made requests that no fixture answers. */
export class UnmatchedRequestError extends Error {
  override readonly name = 'UnmatchedRequestError';
  readonly requests: readonly UnmatchedRequest[];

  constructor(requests: readonly UnmatchedRequest[]) {
    super(requests.map((r) => r.diagnostic).join('\n\n'));
    this.requests = requests;
  }
}

/** Record mode was asked for where it is not allowed (CI) or cannot work. */
export class RecordModeError extends Error {
  override readonly name = 'RecordModeError';
}

/** A request as the mock host sees one hop, with the headers the host would send. */
export interface HopRequest {
  readonly method: string;
  readonly url: RequestUrl;
  /** Lower-case names, trimmed values, including `user-agent`. */
  readonly headers: Readonly<Record<string, string>>;
  readonly body: Uint8Array | undefined;
}

/** A response before the plugin-facing shape: lower-case names, every value of a repeated header. */
export interface HopResponse {
  readonly status: number;
  readonly headers: Readonly<Record<string, readonly string[]>>;
  readonly body: Uint8Array;
}

/** One real request without redirects. Used by record mode; tests inject one that talks to a loopback server. */
export type LiveTransport = (
  request: { readonly method: string; readonly url: string; readonly headers: Readonly<Record<string, string>>; readonly body: Uint8Array | undefined },
  limits: { readonly maxBytes: number; readonly deadlineMs: number },
) => Promise<HopResponse>;

/** What record mode reports (with secrets already removed from every field). */
export interface RecordEvent {
  readonly file: string;
  readonly request: string;
  readonly status: number;
}

export interface RecordOptions {
  /** Values to remove from everything written (raw, base64 and URL-encoded forms), on top of the automatic rules. */
  readonly secrets?: readonly string[];
  /** The real network. Default: `vettedTransport()` (the app's address rule, connection pinned to a vetted address). */
  readonly transport?: LiveTransport;
  /** The environment the CI guard reads. Default: process.env. */
  readonly env?: Readonly<Record<string, string | undefined>>;
  /** Allow record mode although `CI` is set (also `GOLPO_RECORD_ALLOW_CI=1`). */
  readonly allowInCi?: boolean;
  readonly onEvent?: (event: RecordEvent) => void;
}

export interface MockFetchOptions {
  /** The plugin's `permissions.network` entries (or a parsed allowlist). */
  readonly allowlist: readonly string[] | DomainAllowlist;
  /** The plugin id in the default User-Agent. */
  readonly pluginId?: string;
  /** The app version in the default User-Agent. */
  readonly appVersion?: string;
  /** The fixture directory (loaded now; record mode writes there). */
  readonly fixturesDir?: string;
  /** Fixtures given directly instead of `fixturesDir` (tests). */
  readonly fixtures?: readonly Fixture[];
  readonly record?: RecordOptions;
  /**
   * Live mode (harness only, `golpo-plugin test --live`): every hop goes through this transport instead of a fixture,
   * after the same request rules as replay (https, allowlist, port 443 in the URL, redirects). Nothing is recorded.
   * The transport decides where the connection goes (the conformance run against the mock store maps the store's
   * name to its loopback port); the app has no such option.
   */
  readonly live?: LiveTransport;
  /** Secrets to keep out of diagnostics (and of recordings). */
  readonly secrets?: readonly string[];
  readonly limits?: Limits;
  /** Where the entries of the request log go (a MockHost passes its own, which also knows the secrets the host learned). Default: a log of this fetch alone. */
  readonly requestLog?: MockRequestLog;
  /** The largest JSON result (default `maxPluginValueBytes`, 2 MiB); null: only the fetch cap. */
  readonly resultLimitBytes?: number | null;
}

/** Whether record mode was asked for: `flag` (a script's own switch) or `GOLPO_RECORD=1` (or `true`). `golpo-plugin test` has no record flag. */
export function recordModeRequested(flag: boolean, env: Readonly<Record<string, string | undefined>> = process.env): boolean {
  const value = (env['GOLPO_RECORD'] ?? '').toLowerCase();
  return flag || value === '1' || value === 'true';
}

function ciSet(env: Readonly<Record<string, string | undefined>>): boolean {
  const ci = (env['CI'] ?? '').toLowerCase();
  return ci !== '' && ci !== '0' && ci !== 'false';
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function decodeBase64(text: string): Uint8Array | undefined {
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(text)) return undefined;
  if (text.includes('=') ? text.length % 4 !== 0 : text.length % 4 === 1) return undefined;
  return Uint8Array.from(Buffer.from(text, 'base64'));
}

interface ParsedCall {
  readonly url: string;
  readonly method: string;
  /** The plugin's headers after the host's removals, names as given, plus `User-Agent`. */
  readonly headers: Readonly<Record<string, string>>;
  readonly pluginUserAgent: boolean;
  readonly body: Uint8Array | undefined;
  readonly responseType: 'text' | 'json' | 'bytes';
}

/** The mock `host.fetch` of one plugin. */
export class MockFetch {
  private readonly allowlist: DomainAllowlist;
  private readonly limits: Limits;
  private readonly pluginId: string;
  private readonly appVersion: string;
  private readonly fixtures: readonly Fixture[];
  private readonly uses = new Map<Fixture, number>();
  private readonly resultLimit: number | null;
  private readonly secrets: readonly string[];
  private readonly record: RecordOptions | undefined;
  private readonly live: LiveTransport | undefined;
  private readonly fixturesDir: string | undefined;
  private readonly recorded = new Map<string, Fixture[]>();
  /** Every request the mock looked up, hop by hop, in order (what a server would have seen). */
  readonly requests: { method: string; url: string; headers: Record<string, string>; body: string | undefined }[] = [];
  /** Requests no fixture answers. */
  readonly unmatched: UnmatchedRequest[] = [];
  /** One entry per request, redirect hop and refused request, in the app's words (request-log.ts). */
  readonly requestLog: MockRequestLog;

  constructor(options: MockFetchOptions) {
    this.limits = options.limits ?? getLimits();
    this.allowlist = options.allowlist instanceof DomainAllowlist ? options.allowlist : DomainAllowlist.parse(options.allowlist, true);
    this.requestLog = options.requestLog ?? new MockRequestLog({ clock: new MockClock() });
    this.pluginId = options.pluginId ?? 'org.example.plugin';
    this.appVersion = options.appVersion ?? '0.0.0';
    this.fixturesDir = options.fixturesDir;
    this.fixtures = options.fixtures ?? (options.fixturesDir === undefined ? [] : loadFixtureDir(options.fixturesDir));
    this.resultLimit = options.resultLimitBytes === undefined ? this.limits.sandbox.maxPluginValueBytes : options.resultLimitBytes;
    this.secrets = options.secrets ?? options.record?.secrets ?? [];
    this.record = options.record;
    this.live = options.live;
    if (options.record !== undefined && options.live !== undefined) throw new RecordModeError('record mode and live mode cannot be combined');
    if (options.record !== undefined) {
      const env = options.record.env ?? process.env;
      if (ciSet(env) && options.record.allowInCi !== true && env['GOLPO_RECORD_ALLOW_CI'] !== '1') {
        throw new RecordModeError(
          'record mode is off in CI (the CI environment variable is set): fixtures are recorded on an author\'s machine. ' +
            'The scheduled re-recording job sets GOLPO_RECORD_ALLOW_CI=1.',
        );
      }
      if (options.fixturesDir === undefined) throw new RecordModeError('record mode needs a fixtures directory to write to');
    }
  }

  /** True in record mode. */
  get recording(): boolean {
    return this.record !== undefined;
  }

  /** `HarnessEngineOptions.onHostCall`: answers `fetch`, rejects other members. */
  readonly onHostCall = async (member: string, args: readonly unknown[]): Promise<unknown> => {
    if (member !== 'fetch') {
      throw new HostCallRejection({ code: 'plugin-fault', message: `the mock host has no implementation of host.${member} yet` });
    }
    try {
      return await this.fetch(args);
    } catch (e) {
      if (e instanceof FetchFailure) throw e.toRejection();
      throw e;
    }
  };

  /** Throws UnmatchedRequestError when any request found no fixture. */
  assertNoUnmatched(): void {
    if (this.unmatched.length > 0) throw new UnmatchedRequestError([...this.unmatched]);
  }

  /** `host.fetch(...args)`: resolves to `{ status, headers, url, body }` or throws FetchFailure. */
  async fetch(args: readonly unknown[]): Promise<Record<string, unknown>> {
    let call: ParsedCall;
    let headers: Record<string, string>;
    try {
      call = this.parse(args);
      headers = this.checkClient(call);
    } catch (e) {
      if (e instanceof FetchFailure) this.noteNotSent(args, e);
      throw e;
    }
    const first = checkFirstUrl(call.url, this.allowlist, this.limits.fetch.fetchMaxUrlLength);
    if (typeof first === 'string') {
      this.noteRefused({ method: call.method, url: call.url }, headers);
      throw network(first);
    }
    const source = this.live !== undefined ? this.liveOnly : this.record === undefined ? this.replay : this.liveAndRecord;
    return this.follow(call, headers, first, source);
  }

  /** The request log entry of a call whose arguments were refused before any address was looked at. */
  private noteNotSent(args: readonly unknown[], failure: FetchFailure): void {
    const options = args[1];
    const method = typeof options === 'object' && options !== null && typeof (options as { method?: unknown }).method === 'string' ? ((options as { method: string }).method) : 'GET';
    const url = typeof args[0] === 'string' ? args[0] : '';
    this.requestLog.add({ method, url, stage: 'refused', cause: failure.reason, detail: failure.message }, this.redactor());
  }

  /** The request log entry of an address the app's rules refuse: the rule that did is the cause. */
  private noteRefused(request: { method: string; url: string }, headers: Readonly<Record<string, string>>, hop?: number): void {
    const { cause, detail } = explainRefusedAddress(request.url, this.allowlist, this.limits.fetch.fetchMaxUrlLength);
    const redactor = this.redactor();
    for (const [name, value] of Object.entries(headers)) if (isSecretHeader(name)) redactor.noteHeader(name, value);
    this.requestLog.add({ method: request.method, url: request.url, ...(hop === undefined ? {} : { hop }), stage: 'refused', cause, detail }, redactor);
  }

  /** The request log entry of a hop that ended without an answer. */
  private noteFailedHop(facts: RequestFacts, hop: HopRequest, error: unknown): void {
    if (!(error instanceof FetchFailure)) return;
    const redactor = this.diagnosticRedactor(hop);
    if (error.reason === 'no-fixture') {
      const nearest = this.nearestFixture(hop);
      this.requestLog.add(
        { ...facts, stage: 'refused', cause: NO_FIXTURE_CAUSE, detail: this.noFixtureDetail(nearest), ...(nearest === undefined ? {} : { nearestFixture: nearest }) },
        redactor,
      );
      return;
    }
    this.requestLog.add({ ...facts, stage: stageOf(error.reason), cause: error.reason, detail: error.message }, redactor);
  }

  private noFixtureDetail(nearest: NearestFixture | undefined): string {
    if (nearest !== undefined) {
      return `No fixture answers this request. The nearest is ${nearest.request}; it differs: ${nearest.differences.join('; ')}`;
    }
    return this.fixtures.length === 0
      ? 'No fixture answers this request, and there are no fixtures'
      : `No fixture answers this request: none of the ${this.fixtures.length} fixtures has this host and path`;
  }

  /** The fixture with this host and path that differs least, and how; undefined when none has them (then nothing is close). */
  private nearestFixture(hop: HopRequest): NearestFixture | undefined {
    let best: { f: Fixture; reasons: string[] } | undefined;
    for (const f of this.fixtures) {
      const reasons = mismatches(f, hop);
      if (reasons.length === 0) continue;
      if (f.target.host !== hop.url.host || !textMatches(matchPath(f.target), matchPath(hop.url))) continue;
      if (best === undefined || reasons.length < best.reasons.length) best = { f, reasons };
    }
    if (best === undefined) return undefined;
    return {
      request: `${best.f.request.method} ${new Redactor(this.secrets).scrub(best.f.request.url).replaceAll('%5BREDACTED%5D', REDACTED)}`,
      source: best.f.source,
      differences: best.reasons,
    };
  }

  // ---- argument rules: plugin_fetch_service.dart `_parse` --------------------------------------

  private parse(args: readonly unknown[]): ParsedCall {
    const { fetch: f } = this.limits;
    if (args.length === 0 || args.length > 2) throw invalid('expected a URL and optional options');
    const url = args[0];
    if (typeof url !== 'string') throw invalid('the URL must be a string');
    const rawOptions = args.length === 2 ? args[1] : null;
    if (rawOptions !== null && rawOptions !== undefined && !isPlainObject(rawOptions)) throw invalid('options must be an object');
    const options: Record<string, unknown> = isPlainObject(rawOptions) ? rawOptions : {};
    for (const key of Object.keys(options)) if (!OPTION_NAMES.has(key)) throw invalid('unknown option');

    const rawMethod = options['method'];
    if (rawMethod !== undefined && rawMethod !== null && typeof rawMethod !== 'string') throw invalid('method must be a string');
    const method = (typeof rawMethod === 'string' ? rawMethod : 'GET').toUpperCase();
    if (!ALLOWED_METHODS.has(method)) throw invalid('unsupported method');

    const rawHeaders = options['headers'];
    if (rawHeaders !== undefined && rawHeaders !== null && !isPlainObject(rawHeaders)) throw invalid('headers must be an object');
    const given: Record<string, string> = {};
    const seen = new Set<string>();
    for (const [name, value] of Object.entries(isPlainObject(rawHeaders) ? rawHeaders : {})) {
      if (typeof value !== 'string') throw invalid('header values must be strings');
      if (seen.has(name.toLowerCase())) throw invalid('duplicate header name');
      seen.add(name.toLowerCase());
      given[name] = value;
    }
    if (Object.keys(given).length > f.fetchMaxRequestHeaders) throw invalid('too many headers');
    const headers: Record<string, string> = {};
    let userAgent: string | undefined;
    for (const [name, value] of Object.entries(given)) {
      const lower = name.toLowerCase();
      if (HOST_OWNED_HEADERS.has(lower) || lower.startsWith('proxy-')) continue;
      if (lower === 'user-agent') userAgent = value;
      else headers[name] = value;
    }
    const validUa =
      userAgent !== undefined &&
      userAgent.length >= 1 &&
      userAgent.length <= f.fetchMaxUserAgentChars &&
      [...userAgent].every((c) => c.charCodeAt(0) >= 0x20 && c.charCodeAt(0) <= 0x7e);
    headers['User-Agent'] = validUa ? (userAgent as string) : `Golpo/${this.appVersion} (plugin ${this.pluginId})`;

    const rawBody = options['body'];
    let body: Uint8Array | undefined;
    if (typeof rawBody === 'string') {
      body = new TextEncoder().encode(rawBody);
    } else if (isPlainObject(rawBody)) {
      const b64 = rawBody['base64'];
      if (Object.keys(rawBody).length !== 1 || typeof b64 !== 'string') throw invalid('a body object must be exactly {"base64": "..."}');
      body = decodeBase64(b64);
      if (body === undefined) throw invalid('the body is not valid base64');
    } else if (rawBody !== undefined && rawBody !== null) {
      throw invalid('body must be a string or {"base64": "..."}');
    }

    const responseType = options['responseType'] ?? 'text';
    if (responseType !== 'text' && responseType !== 'json' && responseType !== 'bytes') {
      throw invalid('responseType must be "text", "json" or "bytes"');
    }
    return { url, method, headers, pluginUserAgent: validUa, body, responseType };
  }

  // ---- request rules of the client: secure_http_client.dart `_send` ------------------------------

  /** The headers as the client sends them: lower-case names, trimmed values; throws `invalid-request`. */
  private checkClient(call: ParsedCall): Record<string, string> {
    const { fetch: f } = this.limits;
    const out: Record<string, string> = {};
    for (const [name, value] of Object.entries(call.headers)) {
      if (!TOKEN.test(name)) throw invalid('header name');
      const lower = name.toLowerCase();
      if (HOST_OWNED_HEADERS.has(lower) || lower.startsWith('proxy-')) throw invalid(`header ${lower} is set by the host`);
      if (!HEADER_VALUE.test(value)) throw invalid(`header ${lower} value`);
      if (lower in out) throw invalid(`header ${lower} given twice`);
      out[lower] = value.trim();
    }
    let size = 0;
    for (const [name, value] of Object.entries(out)) size += name.length + value.length;
    if (Object.keys(out).length > f.fetchMaxRequestHeaders || size > f.fetchMaxRequestHeaderBytes) {
      throw invalid('too many or too large headers');
    }
    if (call.body !== undefined && (call.method === 'GET' || call.method === 'HEAD')) {
      throw invalid(`a ${call.method} request cannot have a body`);
    }
    return out;
  }

  // ---- the hop loop: redirects as the client follows them ----------------------------------------

  private async follow(
    call: ParsedCall,
    initialHeaders: Record<string, string>,
    first: RequestUrl,
    source: (hop: HopRequest) => Promise<HopResponse>,
  ): Promise<Record<string, unknown>> {
    const { fetch: f } = this.limits;
    let method = call.method;
    let body = call.body;
    let headers = { ...initialHeaders };
    let url = first;
    let redirects = 0;
    for (;;) {
      const request: HopRequest = { method, url, headers: { ...headers }, body };
      const facts: RequestFacts = { method, url: url.display, ...(redirects > 0 ? { hop: redirects } : {}), sent: body?.length ?? 0 };
      let hop: HopResponse;
      try {
        hop = await source(request);
      } catch (e) {
        this.noteFailedHop(facts, request, e);
        throw e;
      }
      const redactor = this.diagnosticRedactor(request);
      const contentType = hop.headers['content-type']?.join(', ');
      const answered: RequestFacts = { ...facts, status: hop.status, received: hop.body.length, ...(contentType === undefined ? {} : { contentType }) };
      const note = (failure?: { stage: RequestStage; cause: string; detail: string }): void => {
        this.requestLog.add({ ...answered, ...failure }, redactor);
      };
      const deliver = (): Record<string, unknown> => {
        try {
          const result = this.result(call, method, url, hop);
          note();
          return result;
        } catch (e) {
          if (e instanceof FetchFailure) note({ stage: stageOf(e.reason), cause: e.reason, detail: e.message });
          throw e;
        }
      };
      // The response head limit of every hop (secure_http_client.dart `_send`, fetchMaxResponseHeaderBytes).
      let headBytes = 0;
      for (const [name, values] of Object.entries(hop.headers)) for (const v of values) headBytes += name.length + v.length;
      if (headBytes > f.fetchMaxResponseHeaderBytes) {
        note({ stage: 'size', cause: 'response-too-large', detail: 'The answer\'s head is larger than allowed' });
        throw network('response-too-large');
      }
      const locations = hop.headers['location'];
      if (!REDIRECT_STATUSES.has(hop.status) || locations === undefined) return deliver();
      if (redirects === f.fetchMaxRedirects) {
        note();
        this.requestLog.add(
          { method, url: locations[0] ?? '', hop: redirects + 1, stage: 'refused', cause: 'too-many-redirects', detail: `Golpo follows at most ${f.fetchMaxRedirects} redirects` },
          redactor,
        );
        throw network('too-many-redirects');
      }
      if (locations.length !== 1) {
        note({ stage: 'reading', cause: 'protocol-error', detail: 'The server sent more than one Location' });
        throw network('protocol-error');
      }
      const next = checkRedirectTarget(url, locations[0] as string, this.allowlist, f.fetchMaxUrlLength);
      if (typeof next === 'string') {
        note();
        this.noteRefused({ method, url: absoluteLocation(url, locations[0] as string) }, request.headers, redirects + 1);
        throw network(next);
      }
      const crossOrigin = next.host !== url.host;
      if ((hop.status === 303 && method !== 'GET' && method !== 'HEAD') || ((hop.status === 301 || hop.status === 302) && method === 'POST')) {
        method = 'GET';
        body = undefined;
        headers = Object.fromEntries(Object.entries(headers).filter(([name]) => !BODY_HEADERS.has(name)));
      } else if (crossOrigin && body !== undefined && body.length > 0) {
        // Following it would hand the body to another host: the plugin gets the 3xx answer instead.
        return deliver();
      }
      note();
      redirects++;
      if (crossOrigin) headers = Object.fromEntries(Object.entries(headers).filter(([name]) => CROSS_ORIGIN_HEADERS.has(name)));
      url = next;
    }
  }

  // ---- the response: plugin_fetch_service.dart `_result` -----------------------------------------

  private result(call: ParsedCall, method: string, url: RequestUrl, hop: HopResponse): Record<string, unknown> {
    const bodyLimit = this.resultLimit === null ? this.limits.fetch.fetchMaxResponseBytes : Math.min(this.resultLimit, this.limits.fetch.fetchMaxResponseBytes);
    if (hop.body.length > bodyLimit) throw network('response-too-large');
    const headers: Record<string, string> = {};
    for (const [name, values] of Object.entries(hop.headers)) {
      const lower = name.toLowerCase();
      if (lower === 'set-cookie' || lower === 'set-cookie2') continue;
      headers[lower] = values.join(', ');
    }
    const noBody = method === 'HEAD' || NO_BODY_STATUSES.has(hop.status);
    let body: unknown;
    if (call.responseType === 'bytes') body = Buffer.from(hop.body).toString('base64');
    else if (call.responseType === 'json') body = this.json(hop.body, noBody);
    else body = decodeText(hop.body, headers['content-type']);
    const result = { status: hop.status, headers, url: url.display, body };
    if (this.resultLimit !== null && Buffer.byteLength(JSON.stringify(result), 'utf8') > this.resultLimit) throw network('response-too-large');
    return result;
  }

  private json(bytes: Uint8Array, noBody: boolean): unknown {
    if (bytes.length === 0 && noBody) return null;
    let value: unknown;
    try {
      value = JSON.parse(new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes));
    } catch {
      throw network('invalid-json');
    }
    // The body sits one level inside the result object (iterative, as the app's check).
    const { maxPluginValueDepth, maxPluginValueItems } = this.limits.sandbox;
    let items = 0;
    const stack: [unknown, number][] = [[value, 2]];
    while (stack.length > 0) {
      const [v, depth] = stack.pop() as [unknown, number];
      if (Array.isArray(v)) {
        items += v.length;
        if (depth > maxPluginValueDepth || items > maxPluginValueItems) throw network('response-too-large');
        for (const e of v) stack.push([e, depth + 1]);
      } else if (isPlainObject(v)) {
        if (depth > maxPluginValueDepth) throw network('response-too-large');
        for (const e of Object.values(v)) stack.push([e, depth + 1]);
      }
    }
    return value;
  }

  // ---- replay ---------------------------------------------------------------------------------

  private readonly replay = (hop: HopRequest): Promise<HopResponse> => {
    this.log(hop);
    const matches = this.fixtures.filter((f) => mismatches(f, hop).length === 0);
    const chosen = matches.find((f) => (this.uses.get(f) ?? 0) === 0) ?? matches[matches.length - 1];
    if (chosen === undefined) {
      const unmatched = this.describeUnmatched(hop);
      this.unmatched.push(unmatched);
      return Promise.reject(new FetchFailure('plugin-fault', 'no-fixture', `no recorded fixture for ${unmatched.request}`));
    }
    this.uses.set(chosen, (this.uses.get(chosen) ?? 0) + 1);
    if (chosen.failure !== undefined) return Promise.reject(simulated(chosen.failure.reason));
    return Promise.resolve(toHop(chosen.response as FixtureResponse));
  };

  private log(hop: HopRequest): void {
    this.requests.push({
      method: hop.method,
      url: hop.url.display,
      headers: { ...hop.headers },
      body: hop.body === undefined ? undefined : new TextDecoder().decode(hop.body),
    });
  }

  private redactor(): Redactor {
    return new Redactor(this.secrets);
  }

  /** A redactor that knows the secrets this request carries (credential headers, token parameters, declared values). */
  private diagnosticRedactor(hop: HopRequest): Redactor {
    const redactor = this.redactor();
    for (const [name, value] of Object.entries(hop.headers)) if (isSecretHeader(name)) redactor.noteHeader(name, value);
    if (hop.url.query !== undefined) redactQuery(hop.url.query, redactor);
    return redactor;
  }

  /** `METHOD url` with token-like parameters and declared secrets removed. */
  private safeRequest(hop: HopRequest): string {
    const redactor = this.diagnosticRedactor(hop);
    const { url } = hop;
    const query = url.query === undefined ? '' : `?${redactQuery(url.query, redactor)}`;
    return redactor.scrub(`${hop.method} https://${url.host}${url.path}${query}`);
  }

  private describeUnmatched(hop: HopRequest): UnmatchedRequest {
    const request = this.safeRequest(hop);
    const lines = [`No recorded fixture matches ${request}`];
    const scored = this.fixtures
      .map((f) => ({ f, reasons: mismatches(f, hop) }))
      .sort((a, b) => a.reasons.length - b.reasons.length)
      .slice(0, 3);
    if (scored.length === 0) {
      lines.push(this.fixturesDir === undefined ? '  There are no fixtures.' : `  There are no fixtures in ${this.fixturesDir}.`);
    } else {
      lines.push('  Closest fixtures:');
      for (const { f, reasons } of scored) {
        lines.push(`    ${f.request.method} ${new Redactor(this.secrets).scrub(f.request.url)} (${f.source})`);
        for (const r of reasons) lines.push(`      does not match: ${r}`);
      }
    }
    lines.push('  Write a fixture for it by hand, or record one with the `record` option of MockHost in your own script, then check it for secrets and commit it.');
    return { request, diagnostic: this.diagnosticRedactor(hop).scrub(lines.join('\n')) };
  }

  // ---- record mode -----------------------------------------------------------------------------

  private readonly liveOnly = async (hop: HopRequest): Promise<HopResponse> => {
    this.log(hop);
    const maxBytes = this.resultLimit === null ? this.limits.fetch.fetchMaxResponseBytes : Math.min(this.resultLimit, this.limits.fetch.fetchMaxResponseBytes);
    const response = await (this.live as LiveTransport)(
      { method: hop.method, url: hop.url.display, headers: hop.headers, body: hop.body },
      { maxBytes, deadlineMs: this.limits.fetch.fetchDeadlineMs },
    );
    if (response.body.length > maxBytes) throw network('response-too-large');
    return { ...response, headers: Object.fromEntries(Object.entries(response.headers).filter(([name]) => !TRANSFER_HEADERS.has(name.toLowerCase()))) };
  };

  /** True in live mode. */
  get isLive(): boolean {
    return this.live !== undefined;
  }

  private readonly liveAndRecord = async (hop: HopRequest): Promise<HopResponse> => {
    const record = this.record as RecordOptions;
    this.log(hop);
    const transport = record.transport ?? vettedTransport();
    const maxBytes = this.resultLimit === null ? this.limits.fetch.fetchMaxResponseBytes : Math.min(this.resultLimit, this.limits.fetch.fetchMaxResponseBytes);
    const response = await transport(
      { method: hop.method, url: hop.url.display, headers: hop.headers, body: hop.body },
      { maxBytes, deadlineMs: this.limits.fetch.fetchDeadlineMs },
    );
    if (response.body.length > maxBytes) throw network('response-too-large');
    // What the plugin gets is what replay will give it: the transport already decoded the transfer.
    const answer: HopResponse = {
      ...response,
      headers: Object.fromEntries(Object.entries(response.headers).filter(([name]) => !TRANSFER_HEADERS.has(name.toLowerCase()))),
    };
    this.save(hop, answer, record);
    return answer;
  };

  private save(hop: HopRequest, response: HopResponse, record: RecordOptions): void {
    const redactor = this.redactor();
    const fixture = buildFixture(hop, response, redactor, `Golpo/${this.appVersion} (plugin ${this.pluginId})`);
    const name = fixtureFileName(fixture.request, hop.url.host);
    // The first hop of a run for this request replaces the file; later ones (a repeated request) extend it.
    const list = this.recorded.get(name) ?? [];
    list.push(fixture);
    this.recorded.set(name, list);
    const file = writeFixtureFile(this.fixturesDir as string, name, list);
    record.onEvent?.({ file, request: `${fixture.request.method} ${fixture.request.url}`, status: response.status });
  }
}

// ---- request log -------------------------------------------------------------------------------

/** Where a request that failed with this `reason` ended (the app's stages, request_log.dart `_explain`). */
function stageOf(reason: string): RequestStage {
  switch (reason) {
    case 'insecure-scheme':
    case 'domain-not-allowed':
    case 'invalid-request':
    case 'too-many-redirects':
      return 'refused';
    case 'address-not-allowed':
    case 'dns-failed':
      return 'lookup';
    case 'connect-failed':
    case 'offline':
      return 'connect';
    case 'tls-failed':
      return 'tls';
    case 'timeout':
      return 'waiting';
    case 'response-too-large':
      return 'size';
    default:
      return 'reading';
  }
}

/** A redirect `Location` as an address, resolved against the address that answered when it is relative. */
function absoluteLocation(current: RequestUrl, location: string): string {
  if (/^[A-Za-z][A-Za-z0-9+.-]*:/.test(location)) return location;
  try {
    return new URL(location, current.display).href;
  } catch {
    return location;
  }
}

/** Which rule refuses `address`, and in a sentence (the app's `explainRefusedAddress`, in its order and words). */
export function explainRefusedAddress(address: string, allowlist: DomainAllowlist, maxLength: number): { cause: string; detail: string } {
  const bad = (detail: string): { cause: string; detail: string } => ({ cause: REQUEST_CAUSES.badAddress, detail });
  if (address.length > maxLength) return bad(`The address is longer than ${maxLength} characters`);
  let uri: URL | undefined;
  try {
    uri = new URL(address);
  } catch {
    uri = undefined;
  }
  if (uri === undefined || /[\\\s\x00-\x1F\x7F]/.test(address)) return bad('The address cannot be read');
  if (uri.protocol !== 'https:') return { cause: 'insecure-scheme', detail: 'Only https addresses are allowed' };
  if (uri.username !== '' || uri.password !== '') return bad('The address must not hold a user name or password');
  if (uri.port !== '' && uri.port !== '443') return { cause: REQUEST_CAUSES.portNotAllowed, detail: 'Only port 443 is allowed' };
  const host = normalizeHostName(uri.hostname);
  if (host === undefined) return bad('The address does not hold the name of a website');
  if (allowlist.patterns.includes(ANY_HOST)) return bad(`${host} is not the name of a public website`);
  return { cause: REQUEST_CAUSES.hostNotInManifest, detail: `${host} is missing from permissions.network` };
}

// ---- matching --------------------------------------------------------------------------------

/** Text equality where `[REDACTED]` in the pattern stands for any text. */
function textMatches(pattern: string, actual: string): boolean {
  if (!pattern.includes(REDACTED)) return pattern === actual;
  const source = pattern
    .split(REDACTED)
    .map((part) => part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
    .join('[\\s\\S]*');
  return new RegExp(`^${source}$`).test(actual);
}

function pairsMatch(pattern: readonly (readonly [string, string])[], actual: readonly (readonly [string, string])[]): boolean {
  if (pattern.length !== actual.length) return false;
  const free = [...actual];
  for (const [name, value] of pattern) {
    const i = free.findIndex(([n, v]) => textMatches(name, n) && textMatches(value, v));
    if (i < 0) return false;
    free.splice(i, 1);
  }
  return true;
}

function jsonMatches(pattern: unknown, actual: unknown): boolean {
  if (pattern === REDACTED) return true;
  if (typeof pattern === 'string') return typeof actual === 'string' && textMatches(pattern, actual);
  if (Array.isArray(pattern)) {
    return Array.isArray(actual) && actual.length === pattern.length && pattern.every((p, i) => jsonMatches(p, actual[i]));
  }
  if (isPlainObject(pattern)) {
    if (!isPlainObject(actual)) return false;
    const keys = Object.keys(pattern);
    return keys.length === Object.keys(actual).length && keys.every((k) => k in actual && jsonMatches(pattern[k], actual[k]));
  }
  return pattern === actual;
}

/** Query pairs as a diagnostic may show them: token-like parameter values hidden. */
function shown(pairs: readonly (readonly [string, string])[]): (readonly [string, string])[] {
  return pairs.map(([name, value]) => [name, isSecretName(name, true) ? REDACTED : value] as const);
}

/** Why `fixture` does not answer `hop`: empty means it does. */
function mismatches(fixture: Fixture, hop: HopRequest): string[] {
  const reasons: string[] = [];
  const { request, target } = fixture;
  if (request.method !== hop.method) reasons.push(`method ${request.method} is not ${hop.method}`);
  if (target.host !== hop.url.host) reasons.push(`host ${target.host} is not ${hop.url.host}`);
  if (!textMatches(matchPath(target), matchPath(hop.url))) reasons.push(`path ${matchPath(target)} is not ${matchPath(hop.url)}`);
  if (!pairsMatch(parsePairs(target.query), parsePairs(hop.url.query))) {
    reasons.push(`query parameters ${JSON.stringify(shown(parsePairs(target.query)))} are not ${JSON.stringify(shown(parsePairs(hop.url.query)))}`);
  }
  for (const [name, value] of Object.entries(request.headers ?? {})) {
    const actual = hop.headers[name];
    if (actual === undefined) reasons.push(`the request has no ${name} header`);
    else if (!textMatches(value, actual)) reasons.push(`header ${name} differs`);
  }
  if (request.body !== undefined) {
    const why = bodyMismatch(request.body, hop.body);
    if (why !== undefined) reasons.push(why);
  }
  return reasons;
}

function bodyMismatch(spec: NonNullable<FixtureRequest['body']>, body: Uint8Array | undefined): string | undefined {
  if (body === undefined) return 'the request has no body';
  const text = new TextDecoder().decode(body);
  if (typeof spec === 'string') return textMatches(spec, text) ? undefined : 'the body text differs';
  if ('base64' in spec) {
    const expected = decodeBase64(spec.base64);
    return expected !== undefined && Buffer.compare(expected, body) === 0 ? undefined : 'the body bytes differ';
  }
  if ('json' in spec) {
    let actual: unknown;
    try {
      actual = JSON.parse(text);
    } catch {
      return 'the body is not JSON';
    }
    return jsonMatches(spec.json, actual) ? undefined : 'the JSON body differs';
  }
  return pairsMatch(spec.form, parsePairs(text)) ? undefined : 'the form body differs';
}

// ---- replay responses ------------------------------------------------------------------------

function simulated(reason: FailureReason): FetchFailure {
  return network(reason);
}

function bodyBytes(body: FixtureResponse['body']): Uint8Array {
  if (body === undefined) return new Uint8Array(0);
  if (typeof body === 'string') return new TextEncoder().encode(body);
  if ('base64' in body) return Uint8Array.from(Buffer.from(body.base64, 'base64'));
  return new TextEncoder().encode(JSON.stringify(body.json));
}

function toHop(response: FixtureResponse): HopResponse {
  const headers: Record<string, string[]> = {};
  for (const [name, value] of Object.entries(response.headers ?? {})) {
    const lower = name.toLowerCase();
    headers[lower] = [...(headers[lower] ?? []), ...(typeof value === 'string' ? [value] : value)];
  }
  return { status: response.status, headers, body: bodyBytes(response.body) };
}

/** The text the plugin gets for `responseType: 'text'`. */
function decodeText(bytes: Uint8Array, contentType: string | undefined): string {
  const charset = /charset\s*=\s*"?([^";\s]+)/i.exec(contentType ?? '')?.[1]?.toLowerCase();
  if (charset === 'iso-8859-1' || charset === 'latin1' || charset === 'us-ascii') return Buffer.from(bytes).toString('latin1');
  const text = new TextDecoder('utf-8', { fatal: false, ignoreBOM: true }).decode(bytes);
  return text.startsWith('﻿') ? text.substring(1) : text;
}

// ---- recording ---------------------------------------------------------------------------------

/** Response headers that describe the transfer, not the answer: the transport decoded them. */
const TRANSFER_HEADERS: ReadonlySet<string> = new Set(['connection', 'content-encoding', 'content-length', 'keep-alive', 'transfer-encoding', 'date']);

function utf8Text(bytes: Uint8Array): string | undefined {
  try {
    return new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes);
  } catch {
    return undefined;
  }
}

/** The fixture for one hop, with every secret removed. */
function buildFixture(hop: HopRequest, response: HopResponse, redactor: Redactor, defaultUserAgent: string): Fixture {
  // 1. request: redact by name, collect the values
  const requestHeaders: Record<string, string> = {};
  for (const [name, value] of Object.entries(hop.headers)) {
    if (name === 'user-agent' && value === defaultUserAgent) continue;
    if (isSecretHeader(name)) {
      redactor.noteHeader(name, value);
      requestHeaders[name] = REDACTED;
    } else {
      requestHeaders[name] = value;
    }
  }
  const query = hop.url.query === undefined ? '' : `?${redactQuery(hop.url.query, redactor)}`;
  let url = `https://${hop.url.host}${hop.url.path}${query}`;

  let requestBody: FixtureRequest['body'];
  if (hop.body !== undefined && hop.body.length > 0) {
    const text = utf8Text(hop.body);
    const type = hop.headers['content-type'] ?? '';
    if (text === undefined) requestBody = { base64: Buffer.from(hop.body).toString('base64') };
    else if (/application\/x-www-form-urlencoded/i.test(type)) {
      requestBody = {
        form: parsePairs(text).map(([n, v]): [string, string] => {
          if (!isSecretName(n, true)) return [n, v];
          redactor.note(v);
          return [n, REDACTED];
        }),
      };
    } else {
      let parsed: unknown;
      let isJson = false;
      if (/json/i.test(type) || /^\s*[{[]/.test(text)) {
        try {
          parsed = JSON.parse(text);
          isJson = true;
        } catch {
          isJson = false;
        }
      }
      requestBody = isJson ? { json: redactor.redactJson(parsed) } : text;
    }
  }

  // 2. response
  const responseHeaders: Record<string, string | string[]> = {};
  for (const [name, values] of Object.entries(response.headers)) {
    const lower = name.toLowerCase();
    if (TRANSFER_HEADERS.has(lower)) continue;
    if (isSecretHeader(lower)) {
      for (const v of values) redactor.noteHeader(lower, v);
      responseHeaders[lower] = values.length === 1 ? REDACTED : values.map(() => REDACTED);
    } else if (lower === 'location') {
      responseHeaders[lower] = values.map((v) => {
        const q = v.indexOf('?');
        return q < 0 ? v : `${v.substring(0, q + 1)}${redactQuery(v.substring(q + 1), redactor)}`;
      });
    } else {
      responseHeaders[lower] = values.length === 1 ? (values[0] as string) : [...values];
    }
  }
  let responseBody: FixtureResponse['body'];
  if (response.body.length > 0) {
    const text = utf8Text(response.body);
    if (text === undefined) responseBody = { base64: Buffer.from(response.body).toString('base64') };
    else {
      const type = (responseHeaders['content-type'] as string | undefined) ?? '';
      let json: { value: unknown } | undefined;
      if (/json/i.test(type) || /^\s*[{[]/.test(text)) {
        try {
          json = { value: JSON.parse(text) };
        } catch {
          json = undefined;
        }
      }
      if (json === undefined) responseBody = text;
      else {
        const redacted = redactor.redactJson(json.value);
        // Keep the server's exact text unless a field had to be replaced.
        responseBody = JSON.stringify(redacted) === JSON.stringify(json.value) ? text : { json: redacted };
      }
    }
  }

  // 3. scrub every known secret from every place it may have been echoed
  url = redactor.scrub(url);
  const scrubBody = (b: BodySpec): BodySpec => {
    if (typeof b === 'string') return redactor.scrub(b);
    if ('json' in b) return { json: redactor.scrubJson(b.json) };
    if ('form' in b) return { form: b.form.map(([n, v]) => [redactor.scrub(n), redactor.scrub(v)] as const) };
    return b;
  };
  const scrubHeaders = <V extends string | readonly string[]>(h: Record<string, V>): Record<string, V> =>
    Object.fromEntries(
      Object.entries(h).map(([k, v]) => [k, (typeof v === 'string' ? redactor.scrub(v) : (v as readonly string[]).map((x) => redactor.scrub(x))) as V]),
    );
  const request: FixtureRequest = {
    method: hop.method,
    url,
    ...(Object.keys(requestHeaders).length === 0 ? {} : { headers: scrubHeaders(requestHeaders) }),
    ...(requestBody === undefined ? {} : { body: scrubBody(requestBody) }),
  };
  const out: FixtureResponse = {
    status: response.status,
    ...(Object.keys(responseHeaders).length === 0 ? {} : { headers: scrubHeaders(responseHeaders) }),
    ...(responseBody === undefined ? {} : { body: scrubBody(responseBody) as NonNullable<FixtureResponse['body']> }),
  };
  const target = parseUrlShape(url) as RequestUrl;
  return { request, response: out, target, source: '(recorded)' };
}

// ---- the real network -------------------------------------------------------------------------

function mapNetworkError(e: unknown): FetchFailure {
  if (e instanceof FetchFailure) return e;
  const name = e instanceof Error ? e.name : '';
  if (name === 'TimeoutError' || name === 'AbortError') return network('timeout');
  const cause = e instanceof Error ? (e as { cause?: unknown }).cause : undefined;
  const code = typeof (cause as { code?: unknown } | undefined)?.code === 'string' ? ((cause as { code: string }).code) : '';
  if (code === 'ENOTFOUND' || code === 'EAI_AGAIN') return network('dns-failed');
  if (code === 'ECONNREFUSED' || code === 'ECONNRESET' || code === 'EHOSTUNREACH' || code === 'ENETUNREACH' || code === 'ETIMEDOUT') return network('connect-failed');
  if (/CERT|TLS|SSL|ERR_TLS/i.test(code)) return network('tls-failed');
  return network('protocol-error');
}

/** Record mode's default transport: one real request with Node's fetch, redirects left to the caller. */
export const nodeTransport: LiveTransport = async (request, limits) => {
  try {
    const response = await fetch(request.url, {
      method: request.method,
      headers: { ...request.headers },
      ...(request.body === undefined ? {} : { body: request.body }),
      redirect: 'manual',
      signal: AbortSignal.timeout(limits.deadlineMs),
    });
    const chunks: Uint8Array[] = [];
    let total = 0;
    const reader = response.body?.getReader();
    if (reader !== undefined) {
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        total += value.length;
        if (total > limits.maxBytes) {
          await reader.cancel();
          throw network('response-too-large');
        }
        chunks.push(value);
      }
    }
    const headers: Record<string, string[]> = {};
    response.headers.forEach((value, name) => {
      if (name.toLowerCase() !== 'set-cookie') headers[name.toLowerCase()] = [value];
    });
    const cookies = response.headers.getSetCookie();
    if (cookies.length > 0) headers['set-cookie'] = cookies;
    return { status: response.status, headers, body: Uint8Array.from(Buffer.concat(chunks)) };
  } catch (e) {
    throw mapNetworkError(e);
  }
};
