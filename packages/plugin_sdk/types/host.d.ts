// Golpo host API 1.4: the `host` object a plugin program against.
//
// Written by hand from `packages/golpo_plugin_host/doc/host-api-v1.md` (section numbers below refer to
// it). `test/host-types-drift.test.ts` keeps the member names, the error codes and the error reasons
// equal to that document, and the document is checked against the app's code, so this file describes
// what the app provides and nothing else.
//
// How `host` is typed. A member that the app grants only for some manifests (`fetch`, `secureStorage`,
// `auth`) does not exist on `host` at run time for the other plugins (reading it gives `undefined`). The
// type `Host<G>` mirrors that: `G` says what the manifest grants, and a member that is not granted has
// the type `NotGranted<"...">`, so calling it is a compile error whose message names the member and the
// permission it needs. The global `host` is `Host<GolpoHostGrants>`; a plugin project states what its
// manifest grants once, by merging into the global interface `GolpoHostGrants`:
//
//     declare global {
//       interface GolpoHostGrants { network: true; secureStorage: true; account: true }
//     }
//
// (The `definePlugin` helper and the project template of the SDK do this from the manifest.)
//
// Everything that crosses the bridge is JSON (section 3 intro, 6.1): `JsonValue` has no `undefined`
// array elements, `Date`, `Map`, `Set`, function, symbol or `BigInt`. A property whose value is
// `undefined` is left out (as `JSON.stringify` does), which is why object properties may be
// `undefined`.

// ---------------------------------------------------------------------------
// JSON values.

/** A JSON primitive. Numbers must be finite; the host refuses `NaN` and infinities. */
export type JsonPrimitive = string | number | boolean | null;

/**
 * A value that can cross the bridge: JSON. Nesting is at most 32 levels (`maxPluginValueDepth`), at
 * most 5000 array items in one whole value (`maxPluginValueItems`) and 2 MiB of JSON text
 * (`maxPluginValueBytes`); a larger value fails with `plugin-fault` reason `output-limit`. A property
 * set to `undefined` is omitted; an `undefined` array element is refused.
 *
 * Declare your own object shapes with `type` aliases: an `interface` has no implicit index signature
 * and is not assignable to a JSON object.
 */
export type JsonValue = JsonPrimitive | readonly JsonValue[] | JsonObject;

/** A JSON object. */
export interface JsonObject {
  readonly [key: string]: JsonValue | undefined;
}

// ---------------------------------------------------------------------------
// Errors (section 5).

/**
 * The five error codes. `auth-required`, `not-entitled`, `rate-limited` and `network` are
 * not faults; `plugin-fault` means the plugin broke the contract or the sandbox limits and counts
 * toward suspension.
 */
export type PluginErrorCode =
  | 'auth-required'
  | 'not-entitled'
  | 'rate-limited'
  | 'network'
  | 'plugin-fault';

/** Reasons of `auth-required`: `cancelled` the user closed the sign-in sheet (a plugin may use it), `sign-in-unavailable` no sheet could be shown (the host's), `sign-in-during-acquire` `openSignIn` was called while `acquire` ran (the host's). */
export type AuthRequiredReason = 'cancelled' | 'sign-in-unavailable' | 'sign-in-during-acquire';

/** Reasons of `not-entitled`: `not-found` (a plugin may use it): the store no longer lists the title. */
export type NotEntitledReason = 'not-found';

/** Reasons of `rate-limited`, all made by the host. A plugin gives none. */
export type RateLimitedReason =
  | 'secure-storage-locked'
  | 'queue-full'
  | 'queue-wait'
  | 'back-off'
  | 'sign-in-busy';

/** Reasons of `network`, all made by the host. A plugin gives none. */
export type NetworkReason =
  | 'offline'
  | 'insecure-scheme'
  | 'domain-not-allowed'
  | 'address-not-allowed'
  | 'response-too-large'
  | 'too-many-redirects'
  | 'dns-failed'
  | 'connect-failed'
  | 'tls-failed'
  | 'timeout'
  | 'protocol-error'
  | 'aborted'
  | 'invalid-json';

/** Reasons of `plugin-fault`, all made by the host. A plugin's own reason on a `plugin-fault` is dropped. */
export type PluginFaultReason =
  | 'invalid-request'
  | 'invalid-argument'
  | 'storage-quota'
  | 'host-error'
  | 'secure-storage-unavailable'
  | 'host-call-limit'
  | 'invalid-descriptor'
  | 'unsupported-cipher'
  | 'invalid-output'
  | 'invalid-method'
  | 'sign-in-domain-not-allowed'
  | 'exception'
  | 'cpu-limit'
  | 'timeout'
  | 'memory-limit'
  | 'output-limit'
  | 'missing-entry-point'
  | 'runtime-error';

/** The reasons each code can carry on an error a plugin can see (what the host made, or what the plugin made). */
export interface PluginErrorReasons {
  readonly 'auth-required': AuthRequiredReason;
  readonly 'not-entitled': NotEntitledReason;
  readonly 'rate-limited': RateLimitedReason;
  readonly network: NetworkReason;
  readonly 'plugin-fault': PluginFaultReason;
}

/** Every reason of every code. */
export type PluginErrorReason = PluginErrorReasons[PluginErrorCode];

/**
 * An error made by `host.PluginError`, or one the host made when a host call failed (rethrow it
 * unchanged; test `e.code`). Frozen. Its `message` is plain text of at most 200 characters
 * (`maxPluginErrorMessageChars`) once the host reports it, with secrets replaced by `[redacted]`.
 */
export interface PluginError<C extends PluginErrorCode = PluginErrorCode> extends Error {
  /** The error code: test it to tell the kinds of failure apart. */
  readonly code: C;
  /** Plain text for the log and for people, not for code to parse. */
  readonly message: string;
  /** Present only when a reason was given (by the plugin from its small vocabulary, or by the host). */
  readonly reason?: PluginErrorReasons[C];
  /** Seconds to wait; the host honours it only for `rate-limited` (rounded up, at most 3600, `maxPluginRetryAfterSeconds`). */
  readonly retryAfterSeconds?: number;
  /** Where the error was made, when the sandbox records it. */
  readonly stack?: string;
}

/** Options of the `PluginError` constructor for a code that carries no reason and no retry hint. */
export interface PluginErrorNoOptions {
  readonly reason?: undefined;
  readonly retryAfterSeconds?: undefined;
}

/** Options of a code whose plugin-made reason is `R`. */
export interface PluginErrorReasonOptions<R extends string> {
  readonly reason?: R | undefined;
  readonly retryAfterSeconds?: undefined;
}

/**
 * Since API 1.2. What a still-preparing `getDownload` answer may say about the preparation: where the files are
 * being prepared and how far that is. Every member is optional and advisory: the host keeps a member only when it
 * passes its rule and drops it otherwise (never an error), ignores unknown members, and shows what it kept only
 * inside its own fixed sentences ("Sent to TorBox. Preparing: 42%"), never in a notification or a log.
 */
export interface PreparingDetail {
  /**
   * Where the files are being prepared. Kept only when, after trimming, it is at most 40 characters
   * (`maxPreparingProviderChars`) of one line with no control, bidi or zero-width character, contains no secret,
   * and equals, character for character, the `label` of an option of one of this plugin's own `enum` settings.
   */
  readonly provider?: string | undefined;
  /** The provider's own fraction done, from 0 to 1. Any other value (NaN, negative, above 1) means unknown. */
  readonly progress?: number | undefined;
  /**
   * How far the provider is: accepted and waiting, fetching the files, or copying them to its storage. `queued` with a
   * `progress` above 0 means that the provider has a part of the files and has stopped because nobody shares the rest
   * at the moment: the app says so ("Stopped at 93%"). Send no `progress` with `queued` for any other wait.
   */
  readonly stage?: 'queued' | 'fetching' | 'finalising' | undefined;
}

/** Options of `rate-limited`: a retry hint, no reason, and (since API 1.2) a preparing detail. */
export interface PluginErrorRetryOptions<V extends string = ApiVersion> {
  readonly reason?: undefined;
  /** Seconds before the host calls the same entry point again. Negative and non-finite values are dropped. */
  readonly retryAfterSeconds?: number | undefined;
  /**
   * Since API 1.2. The detail of a still-preparing download: honoured only on a `getDownload` answer that also
   * has `retryAfterSeconds`, ignored on every other entry point and code, and dropped for a plugin that declares
   * an earlier API.
   */
  readonly preparing?: '1.2' extends Minors<V> ? PreparingDetail | undefined : NotInApiMinor<'preparing', '1.2', V>;
}

/**
 * `host.PluginError(code, message?, options?)`: call it with or without `new` and throw the result.
 * Only the reasons a plugin may use are accepted: `cancelled` for `auth-required`
 * and `not-found` for `not-entitled`; any other reason is dropped by the host. A thrown value that is
 * not a `PluginError`, and `plugin-fault`, are reported as a fault with reason `exception`. At run time
 * a `code` that is not a string, a `message` that is neither a string nor `undefined`, or options
 * that are not an object make the constructor throw a `TypeError`.
 */
// `rate-limited` is the last overload of each kind so that a wrong `preparing` option is reported against it, with
// the error naming the API minor that added it.
export interface PluginErrorConstructor<V extends string = ApiVersion> {
  new (
    code: 'auth-required',
    message?: string,
    options?: PluginErrorReasonOptions<'cancelled'> | null,
  ): PluginError<'auth-required'>;
  new (
    code: 'not-entitled',
    message?: string,
    options?: PluginErrorReasonOptions<'not-found'> | null,
  ): PluginError<'not-entitled'>;
  new (
    code: 'network',
    message?: string,
    options?: PluginErrorNoOptions | null,
  ): PluginError<'network'>;
  new (
    code: 'plugin-fault',
    message?: string,
    options?: PluginErrorNoOptions | null,
  ): PluginError<'plugin-fault'>;
  new (
    code: 'rate-limited',
    message?: string,
    options?: PluginErrorRetryOptions<V> | null,
  ): PluginError<'rate-limited'>;
  (
    code: 'auth-required',
    message?: string,
    options?: PluginErrorReasonOptions<'cancelled'> | null,
  ): PluginError<'auth-required'>;
  (
    code: 'not-entitled',
    message?: string,
    options?: PluginErrorReasonOptions<'not-found'> | null,
  ): PluginError<'not-entitled'>;
  (
    code: 'network',
    message?: string,
    options?: PluginErrorNoOptions | null,
  ): PluginError<'network'>;
  (
    code: 'plugin-fault',
    message?: string,
    options?: PluginErrorNoOptions | null,
  ): PluginError<'plugin-fault'>;
  (
    code: 'rate-limited',
    message?: string,
    options?: PluginErrorRetryOptions<V> | null,
  ): PluginError<'rate-limited'>;
  readonly prototype: PluginError;
}

// ---------------------------------------------------------------------------
// host.fetch (section 3.4).

/** The methods the host allows. `CONNECT` and `TRACE` are refused. The host upper-cases the value first, so lower case is accepted. */
export type FetchMethod = 'DELETE' | 'GET' | 'HEAD' | 'OPTIONS' | 'PATCH' | 'POST' | 'PUT';

/** How `host.fetch` hands back the body. */
export type FetchResponseType = 'text' | 'json' | 'bytes';

/** A request body: text (sent as UTF-8) or binary data as standard base64. */
export type FetchBody = string | { readonly base64: string };

/**
 * Options of `host.fetch`. Only these four keys exist: any other key is refused with `plugin-fault`
 * reason `invalid-request`.
 */
export interface FetchOptions<R extends FetchResponseType = FetchResponseType> {
  /** Default `GET`. */
  readonly method?: FetchMethod | Lowercase<FetchMethod> | undefined;
  /**
   * Request headers, string values only. Two names that differ only in case are refused (`duplicate
   * header name`), as are more than 64 (`fetchMaxRequestHeaders`). The host removes without an error
   * `accept-encoding`, `connection`, `content-length`, `expect`, `host`, `http2-settings`, `keep-alive`,
   * `te`, `trailer`, `transfer-encoding`, `upgrade` and every `proxy-*` name. `Cookie` is sent.
   *
   * On a redirect to another host only `accept`, `accept-language`, `if-match`, `if-modified-since`,
   * `if-none-match`, `if-range`, `if-unmodified-since`, `range` and `user-agent` go along. Every other
   * header is dropped, also when a later redirect returns to the first host.
   *
   * `User-Agent` (matched without case): a value of 1 to 256 printable ASCII characters
   * (`fetchMaxUserAgentChars`) is sent unchanged on every hop. Without one, or with an empty, longer or
   * non-printable-ASCII value, the host sends `Golpo/<app version> (plugin <plugin id>)`: an unusable
   * value is replaced, the call does not fail. The host never sends the system client's own
   * `User-Agent`. It applies to this plugin's `host.fetch` requests only.
   */
  readonly headers?: { readonly [name: string]: string } | undefined;
  /**
   * Never sent to another host. A redirect that would send it there (307 and 308, and 301 and 302 for
   * methods other than `POST`) is not followed: its 3xx answer is returned.
   */
  readonly body?: FetchBody | undefined;
  /** Default `text`. */
  readonly responseType?: R | undefined;
}

/** The answer of `host.fetch`. A 3xx that was not followed, a 4xx and a 5xx are returned, not thrown. */
export interface FetchResponse<Body> {
  /** The HTTP status. */
  readonly status: number;
  /** Lower-case names; a repeated header is joined with `, `; `set-cookie` and `set-cookie2` are never included. */
  readonly headers: { readonly [name: string]: string };
  /** The final URL after redirects, without the fragment. */
  readonly url: string;
  /**
   * By `responseType`: `text` the decoded text (ISO-8859-1, latin1 or US-ASCII `charset`, else UTF-8, no
   * byte order mark); `json` the parsed value (`null` for an empty HEAD, 204, 205 or 304 body; invalid
   * JSON rejects with `network` reason `invalid-json`); `bytes` standard base64 text.
   */
  readonly body: Body;
}

/**
 * `host.fetch(url, options?)`: one HTTPS request to a host on `permissions.network`. Resolves for every
 * HTTP answer; rejects with a `PluginError` of code `network` (reasons in `NetworkReason`: offline,
 * `domain-not-allowed`, `insecure-scheme`, `timeout`, ...) or `plugin-fault` reason
 * `invalid-request`. At most 6 requests run at once per plugin (`fetchMaxConcurrent`), 5 redirects are
 * followed (`fetchMaxRedirects`), the call fails with `timeout` after 20 seconds (`fetchDeadlineMs`), and a
 * body over 2 MiB (`maxPluginValueBytes`) is refused with `response-too-large`.
 */
export interface HostFetch {
  (
    url: string,
    options?: FetchOptions<'text'> | null,
  ): Promise<FetchResponse<string>>;
  (
    url: string,
    options: FetchOptions<'bytes'> & { readonly responseType: 'bytes' },
  ): Promise<FetchResponse<string>>;
  /** `responseType: 'json'`, or options whose `responseType` is only known at run time: the body is a JSON value (a string for the other types). */
  (url: string, options: FetchOptions): Promise<FetchResponse<JsonValue>>;
}

// ---------------------------------------------------------------------------
// host.storage, host.secureStorage, host.settings (sections 3.5, 3.7, 3.8).

/**
 * `host.storage`: the plugin's private key-value store (persists across restarts and updates, wiped
 * on removal). Keys are 1 to 256 UTF-16 units (`maxStorageKeyChars`) without NUL or lone surrogates; 1 MiB in total
 * (`pluginStorageQuotaBytes`), 1000 entries (`maxStorageEntries`). Failures reject with `plugin-fault`
 * reasons `invalid-argument`, `storage-quota` or `host-error`.
 */
export interface HostStorage {
  /** The stored value, or `null` when the key is absent. */
  get(key: string): Promise<JsonValue>;
  /** Stores a JSON value (nesting at most 32 levels, finite numbers). Resolves to `null`. */
  set(key: string, value: JsonValue): Promise<null>;
  /** Removes the key; an absent key is ignored. Resolves to `null`. */
  remove(key: string): Promise<null>;
  /** The stored keys in UTF-16 code unit order (at most 1000). */
  keys(): Promise<string[]>;
}

/**
 * `host.secureStorage`: a private store in the platform keychain, granted only with
 * `permissions.secureStorage: true`. Keys are 1 to 64 characters of `A-Z a-z 0-9 _ -`
 * (`maxSecureStorageKeyChars`), values strings of at most 8 KiB of UTF-8 (`maxSecureStorageValueBytes`), at most 32 entries
 * (`maxSecureStorageEntries`).
 * Failures reject with `plugin-fault` reasons `invalid-argument`, `storage-quota`,
 * `secure-storage-unavailable` or `host-error`, or `rate-limited` reason `secure-storage-locked`
 * (retry after 60 seconds, `secureStorageLockedRetryAfterSeconds`).
 */
export interface HostSecureStorage {
  /** The stored string, or `null`. */
  get(key: string): Promise<string | null>;
  /** Stores a string. Resolves to `null`. */
  set(key: string, value: string): Promise<null>;
  /** Removes the key. Resolves to `null`. */
  remove(key: string): Promise<null>;
}

/** The effective value of a setting the manifest declares: a string (also an enum's option), a boolean or an integer. */
export type SettingValue = string | number | boolean;

/** `host.settings`: the user's value of each setting the manifest declares, or its declared default. */
export interface HostSettings<V extends string = ApiVersion> {
  /** The effective value, or `null` for a key the manifest does not declare. */
  get(key: string): Promise<SettingValue | null>;
  /** Every declared setting, in declaration order. */
  all(): Promise<{ readonly [key: string]: SettingValue }>;
  /**
   * Since API 1.1. The stored value of a setting of type `secret`, or `null` when the user has not set it.
   * `get` of a secret key gives `null` and `all()` leaves it out; the host keeps the value out of the log.
   * A key that is undeclared or not of type `secret` rejects with `plugin-fault` reason `invalid-argument`.
   * A plugin that declares API 1.0 does not have it: using it is a compile error naming API 1.1.
   */
  readonly secret: '1.1' extends Minors<V> ? (key: string) => Promise<string | null> : NotInApiMinor<'secret', '1.1', V>;
}

// ---------------------------------------------------------------------------
// host.crypto (section 3.10).

/** What `host.crypto.sha256` hashes: a string (as its UTF-8 bytes), or bytes as canonical standard base64 with padding. */
export type CryptoData = string | { readonly base64: string };

/**
 * `host.crypto`: secure random bytes and SHA-256, for every plugin, with no permission. Use it for every secret or
 * unguessable value (an OAuth `state`, a PKCE verifier); `Math.random` is not a secure generator. Bytes are standard
 * base64 text with padding, as in `host.fetch`; OAuth and PKCE want base64url without padding, so replace `+` with
 * `-`, `/` with `_` and drop the trailing `=`. Neither call writes to the plugin's log. A bad argument rejects with
 * `plugin-fault` reason `invalid-argument`.
 */
export interface HostCrypto {
  /**
   * The standard base64 text of `length` bytes from the platform's secure generator, made on the host side of the
   * bridge: the plugin can neither seed nor read the generator. `length` is an integer from 1 to 1024
   * (`maxCryptoRandomBytes`); 32 bytes make a 43-character PKCE verifier once in base64url.
   */
  randomBytes(length: number): Promise<string>;
  /**
   * The standard base64 text of the 32-byte SHA-256 digest of `data`: a string, hashed as UTF-8 (a lone surrogate
   * is refused), or `{ base64 }` with canonical standard base64 (padding required, no URL-safe alphabet). At most
   * 64 KiB of input (`maxCryptoHashInputBytes`), refused from its length before hashing.
   */
  sha256(data: CryptoData): Promise<string>;
}

// ---------------------------------------------------------------------------
// host.log (section 3.9).

/** The structured part of a log entry: a JSON object of at most 4000 characters (`maxLogFieldsChars`) as JSON text; a larger or non-object `fields` is dropped. */
export type LogFields = JsonObject;

/** One log method of `host.log`: `(message?, fields?)`. */
export type LogMethod = (message?: JsonValue, fields?: LogFields) => void;

/**
 * `host.log`: writes entries to the plugin's own log, at four levels. A method writes one entry and returns
 * nothing (it does not wait). A non-string message is written as its JSON text, a missing one as an empty
 * string; the message is cut to 2000 characters (`maxLogMessageChars`). Registered secrets are redacted.
 */
export interface HostLog {
  /** Writes a `debug` entry: detail for tracing a problem. */
  readonly debug: LogMethod;
  /** Writes an `info` entry: something that happened as expected. */
  readonly info: LogMethod;
  /** Writes a `warn` entry: something unexpected that the plugin handled. */
  readonly warn: LogMethod;
  /** Writes an `error` entry: something that failed. */
  readonly error: LogMethod;
}

// ---------------------------------------------------------------------------
// host.auth (section 3.6).

/** The argument of `host.auth.openSignIn`. Any other key, or a second argument, is refused with `plugin-fault` reason `invalid-argument`. */
export interface SignInOptions {
  /**
   * The sign-in start URL: at most 4096 characters, `https` on port 443 without user info, and its host
   * must be exactly one of `permissions.signIn` (no subdomain). Otherwise the call rejects with
   * `plugin-fault` reason `sign-in-domain-not-allowed` and no sheet opens.
   */
  readonly url: string;
  /**
   * Cookie names to capture (at most 16 distinct RFC 6265 tokens of at most 256 characters). Absent,
   * `null` or empty opens the platform's authentication session and `cookies` is empty; a list opens
   * Golpo's isolated in-app web view and the named cookies are returned.
   */
  readonly captureCookies?: readonly string[] | null | undefined;
}

/** A cookie captured by a sign-in sheet. */
export interface SignInCookie {
  readonly name: string;
  readonly value: string;
  /** The `permissions.signIn` host the cookie is for. */
  readonly domain: string;
}

/** What `host.auth.openSignIn` resolves to, only when the page navigated to `host.auth.callbackUrl`. */
export interface SignInResult {
  /** The callback URL with its query and fragment, as the page sent it. */
  readonly callbackUrl: string;
  /** Only the cookies asked for, on `permissions.signIn` hosts, at most 64. Always empty without `captureCookies`. */
  readonly cookies: readonly SignInCookie[];
}

/**
 * `host.auth`: exists only when the manifest declares the `account` capability (and so
 * `permissions.signIn`). The host shows its own warning first for a plugin that is not first-party.
 * `openSignIn` rejects with `auth-required` reason `cancelled` (the user closed the sheet),
 * `sign-in-unavailable` or `sign-in-during-acquire` (always, while `acquire` runs), `rate-limited` reason `sign-in-busy` (another sheet is open), or `plugin-fault`
 * reasons `invalid-argument` and `sign-in-domain-not-allowed`. Always send an OAuth `state` and a PKCE
 * challenge and check `state` before using the code.
 */
export interface HostAuth {
  /**
   * Opens the host-owned sign-in sheet. Its deadline is paused while the user waits, for at most 15 minutes per call.
   * Never from `acquire`: the user confirmed the spend for the account that is signed in, so no sheet opens then.
   */
  openSignIn(options: SignInOptions): Promise<SignInResult>;
  /**
   * The only address that completes this plugin's sign-in sheet: send it to the store as the OAuth redirect
   * address, as given. `golpo-plugin://callback/<plugin id>` in the store edition,
   * `golpo-open-plugin://callback/<plugin id>` in the open edition. A string, not a function.
   */
  readonly callbackUrl: string;
}

// ---------------------------------------------------------------------------
// The `host` object (section 3).

/**
 * What a manifest grants, as far as the host API depends on it. A key that is not `true` grants nothing.
 * `apiVersion` is the minor the manifest declares: a member a later minor added is not on `host`.
 */
export interface HostGrants {
  /** The declared `apiVersion` (for example `'1.0'`). Absent means "every minor this SDK knows". */
  readonly apiVersion?: string;
  /** `permissions.network` lists at least one domain: grants `host.fetch`. */
  readonly network?: boolean;
  /** `permissions.secureStorage` is `true`: grants `host.secureStorage`. */
  readonly secureStorage?: boolean;
  /** The `account` capability is declared: grants `host.auth`. */
  readonly account?: boolean;
}

/** The type of a member the manifest does not grant: it does not exist at run time (`undefined`), and using it is a compile error that names `Why`. */
export interface NotGranted<Why extends string> {
  readonly notGranted: Why;
}

/** The members every plugin has (`crypto` included: it needs no permission). */
export interface HostBase<V extends string = ApiVersion> {
  /** The plugin's declared API version, for example `"1.0"`, even on an app that supports a newer minor. */
  readonly apiVersion: string;
  /** The error constructor. */
  readonly PluginError: PluginErrorConstructor<V>;
  readonly log: HostLog;
  readonly storage: HostStorage;
  readonly settings: HostSettings<V>;
  readonly crypto: HostCrypto;
}

// ---------------------------------------------------------------------------
// API minors (host-api-v1.md section 1).
//
// A minor adds only optional members, and a plugin sees only the members of the minor it declared. The
// two interfaces below are the registry the SDK gates on. API 1.1 added only `host.settings.secret`, a member
// of a member: `HostSettings<V>` types it from `ApiMinorsUpTo` directly, so `HostMembersSince` has nothing for
// 1.1. API 1.2 added only the `preparing` option of a `rate-limited` error, typed the same way by
// `PluginErrorRetryOptions<V>`. API 1.3 added only the entry `"*"` of `permissions.network` in the manifest, and API 1.4 only the
// optional `tags` of an item (contracts.d.ts), so `host` has nothing new for them. A later minor's author adds one line to each interface (module augmentation does the same in the
// type tests, with a clearly marked pretend minor):
//
//     interface ApiMinorsUpTo { '1.1': '1.0' | '1.1' }          // the minors 1.1 includes
//     interface HostMembersSince { '1.1': { readonly newMember: ... } }
//     interface OptionalEntryPointsSince { '1.1': { newEntryPoint(...): Promise<...> } }  // entry-points.d.ts
//
// A plugin that declares `1.0` then gets a compile error naming the member and the minor on use.

/** For each API minor the SDK knows, the minors whose members it includes (itself and the earlier ones). */
export interface ApiMinorsUpTo {
  readonly '1.0': '1.0';
  readonly '1.1': '1.0' | '1.1';
  readonly '1.2': '1.0' | '1.1' | '1.2';
  readonly '1.3': '1.0' | '1.1' | '1.2' | '1.3';
  readonly '1.4': '1.0' | '1.1' | '1.2' | '1.3' | '1.4';
}

/** A declared API minor the SDK has types for. */
export type ApiVersion = keyof ApiMinorsUpTo;

/** The members of `host` each minor added, beyond `HostBase` and the grants (none in 1.0: every member is `since` 1.0). */
export interface HostMembersSince {
  readonly '1.0': Record<never, never>;
}

/** The type of a member that exists only in a later API minor than the plugin declared: using it is a compile error naming the member and the minor. */
export interface NotInApiMinor<Member extends string, Since extends string, Declared extends string> {
  readonly notInDeclaredApiMinor: `${Member} was added in API ${Since}; this plugin declares API ${Declared}`;
}

type Minors<V> = V extends keyof ApiMinorsUpTo ? ApiMinorsUpTo[V] : never;

/** Every member map of `Since` that the declared version includes, as one intersection. */
export type IncludedMembers<Since, V> = UnionToIntersection<Since[Extract<Minors<V>, keyof Since>]>;

type UnionToIntersection<U> = (U extends unknown ? (value: U) => void : never) extends (value: infer I) => void ? I : never;

type LaterMinors<Since, V> = Exclude<keyof Since, Minors<V>>;

/** The member names that minors after the declared one added. */
export type LaterKeys<Since, V> = { [M in LaterMinors<Since, V>]: keyof Since[M] }[LaterMinors<Since, V>];

/** The minor that added the member `K`. */
export type SinceOf<Since, K> = { [M in keyof Since]: K extends keyof Since[M] ? M : never }[keyof Since];

/** The version `host` is typed for: the grants' `apiVersion`, else every minor the SDK knows. */
type GrantedVersion<G> = G extends { readonly apiVersion: infer V extends string } ? V : keyof ApiMinorsUpTo;

/** The members a later minor added, as `NotInApiMinor` (when the grants say which minor is declared). */
type LaterHostMembers<V> = {
  readonly [K in LaterKeys<HostMembersSince, V> & string]: NotInApiMinor<K, SinceOf<HostMembersSince, K> & string, V & string>;
};

/** The member granted by a network domain. */
export interface HostWithFetch {
  readonly fetch: HostFetch;
}

/** The member granted by `permissions.secureStorage`. */
export interface HostWithSecureStorage {
  readonly secureStorage: HostSecureStorage;
}

/** The member granted by the `account` capability. */
export interface HostWithAccount {
  readonly auth: HostAuth;
}

/**
 * The `host` object for a manifest that grants `G` (API 1.0). The object is frozen: assigning to a
 * member has no effect, and the types are `readonly`. A member that `G` does not grant has the type
 * `NotGranted<...>`.
 */
export type Host<G extends HostGrants = Record<never, never>> = HostBase<GrantedVersion<G>> &
  IncludedMembers<HostMembersSince, GrantedVersion<G>> &
  LaterHostMembers<GrantedVersion<G>> &
  (G extends { readonly network: true }
    ? HostWithFetch
    : {
        readonly fetch: NotGranted<'host.fetch needs a network domain in permissions.network'>;
      }) &
  (G extends { readonly secureStorage: true }
    ? HostWithSecureStorage
    : {
        readonly secureStorage: NotGranted<'host.secureStorage needs permissions.secureStorage: true'>;
      }) &
  (G extends { readonly account: true }
    ? HostWithAccount
    : {
        readonly auth: NotGranted<'host.auth needs the account capability (and permissions.signIn)'>;
      });

declare global {
  /**
   * What this project's manifest grants. Empty by default; merge into it to say what the manifest
   * declares (`network: true`, `secureStorage: true`, `account: true`).
   */
  // eslint-disable-next-line @typescript-eslint/no-empty-object-type
  interface GolpoHostGrants {}

  /** The host API of the plugin being written. */
  const host: Host<GolpoHostGrants>;
}
