---
title: Host API reference
targets: "1.4"
---

# Host API reference

> This page is generated from `packages/plugin_sdk/types/host.d.ts` by `npm run docs:gen:host`. Do not edit it by hand: change the source and run the command again.

The `host` object is how a plugin reaches the network, its storage, its settings, the log and the sign-in sheet. This page lists every member of `host` in host API 1.4: its signature, what grants it, its limits and its errors.

A member that your manifest does not grant is missing from `host` at run time, and using it is a compile error. The signatures below are the declarations you compile against. The limits come from `policy/limits.json`. For what the host does when a call fails, see the [error code reference](errors.md#run-time-error-codes).

## Members

| Member | Granted by | Summary |
| --- | --- | --- |
| `host.apiVersion` | nothing (every plugin has it). | The plugin's declared API version, for example `"1.0"`, even on an app that supports a newer minor. |
| `host.PluginError` | nothing (every plugin has it). | The error constructor. |
| `host.log` | nothing (every plugin has it). | `host.log`: writes entries to the plugin's own log, at four levels. |
| `host.log.debug` | nothing (every plugin has it). | Writes a `debug` entry: detail for tracing a problem. |
| `host.log.info` | nothing (every plugin has it). | Writes an `info` entry: something that happened as expected. |
| `host.log.warn` | nothing (every plugin has it). | Writes a `warn` entry: something unexpected that the plugin handled. |
| `host.log.error` | nothing (every plugin has it). | Writes an `error` entry: something that failed. |
| `host.storage` | nothing (every plugin has it). | `host.storage`: the plugin's private key-value store (persists across restarts and updates, wiped on removal). |
| `host.storage.get` | nothing (every plugin has it). | The stored value, or `null` when the key is absent. |
| `host.storage.set` | nothing (every plugin has it). | Stores a JSON value (nesting at most 32 levels, finite numbers). |
| `host.storage.remove` | nothing (every plugin has it). | Removes the key; an absent key is ignored. |
| `host.storage.keys` | nothing (every plugin has it). | The stored keys in UTF-16 code unit order (at most 1000). |
| `host.settings` | nothing (every plugin has it). | `host.settings`: the user's value of each setting the manifest declares, or its declared default. |
| `host.settings.get` | nothing (every plugin has it). | The effective value, or `null` for a key the manifest does not declare. |
| `host.settings.all` | nothing (every plugin has it). | Every declared setting, in declaration order. |
| `host.settings.secret` | nothing (every plugin has it). | Since API 1.1. |
| `host.crypto` | nothing (every plugin has it). | `host.crypto`: secure random bytes and SHA-256, for every plugin, with no permission. |
| `host.crypto.randomBytes` | nothing (every plugin has it). | The standard base64 text of `length` bytes from the platform's secure generator, made on the host side of the bridge: the plugin can neither seed nor read the generator. |
| `host.crypto.sha256` | nothing (every plugin has it). | The standard base64 text of the 32-byte SHA-256 digest of `data`: a string, hashed as UTF-8 (a lone surrogate is refused), or `{ base64 }` with canonical standard base64 (padding required, no URL-safe alphabet). |
| `host.fetch` | a network domain in `permissions.network`. | `host.fetch(url, options?)`: one HTTPS request to a host on `permissions.network`. |
| `host.secureStorage` | `permissions.secureStorage: true`. | `host.secureStorage`: a private store in the platform keychain, granted only with `permissions.secureStorage: true`. |
| `host.secureStorage.get` | `permissions.secureStorage: true`. | The stored string, or `null`. |
| `host.secureStorage.set` | `permissions.secureStorage: true`. | Stores a string. |
| `host.secureStorage.remove` | `permissions.secureStorage: true`. | Removes the key. |
| `host.auth` | the account capability (and `permissions.signIn`). | `host.auth`: exists only when the manifest declares the `account` capability (and so `permissions.signIn`). |
| `host.auth.openSignIn` | the account capability (and `permissions.signIn`). | Opens the host-owned sign-in sheet. |
| `host.auth.callbackUrl` | the account capability (and `permissions.signIn`). | The only address that completes this plugin's sign-in sheet: send it to the store as the OAuth redirect address, as given. |

## `host.apiVersion`

The plugin's declared API version, for example `"1.0"`, even on an app that supports a newer minor.

Granted by: nothing (every plugin has it).

Type: `string`.

## `host.PluginError`

The error constructor.

`host.PluginError(code, message?, options?)`: call it with or without `new` and throw the result. Only the reasons a plugin may use are accepted: `cancelled` for `auth-required` and `not-found` for `not-entitled`; any other reason is dropped by the host. A thrown value that is not a `PluginError`, and `plugin-fault`, are reported as a fault with reason `exception`. At run time a `code` that is not a string, a `message` that is neither a string nor `undefined`, or options that are not an object make the constructor throw a `TypeError`.

Granted by: nothing (every plugin has it).

```ts illustrative
new PluginError(code: 'auth-required', message?: string, options?: PluginErrorReasonOptions<'cancelled'> | null): PluginError<'auth-required'>
new PluginError(code: 'not-entitled', message?: string, options?: PluginErrorReasonOptions<'not-found'> | null): PluginError<'not-entitled'>
new PluginError(code: 'network', message?: string, options?: PluginErrorNoOptions | null): PluginError<'network'>
new PluginError(code: 'plugin-fault', message?: string, options?: PluginErrorNoOptions | null): PluginError<'plugin-fault'>
new PluginError(code: 'rate-limited', message?: string, options?: PluginErrorRetryOptions<keyof ApiMinorsUpTo> | null | undefined): PluginError<'rate-limited'>
PluginError(code: 'auth-required', message?: string, options?: PluginErrorReasonOptions<'cancelled'> | null): PluginError<'auth-required'>
PluginError(code: 'not-entitled', message?: string, options?: PluginErrorReasonOptions<'not-found'> | null): PluginError<'not-entitled'>
PluginError(code: 'network', message?: string, options?: PluginErrorNoOptions | null): PluginError<'network'>
PluginError(code: 'plugin-fault', message?: string, options?: PluginErrorNoOptions | null): PluginError<'plugin-fault'>
PluginError(code: 'rate-limited', message?: string, options?: PluginErrorRetryOptions<keyof ApiMinorsUpTo> | null | undefined): PluginError<'rate-limited'>
```

An error made by `host.PluginError`, or one the host made when a host call failed (rethrow it unchanged; test `e.code`). Frozen. Its `message` is plain text of at most 200 characters (`maxPluginErrorMessageChars`) once the host reports it, with secrets replaced by `[redacted]`.

The error has these members:

- `readonly code: C`: The error code: test it to tell the kinds of failure apart.
- `readonly message: string`: Plain text for the log and for people, not for code to parse.
- `readonly reason?: PluginErrorReasons[C]`: Present only when a reason was given (by the plugin from its small vocabulary, or by the host).
- `readonly retryAfterSeconds?: number`: Seconds to wait; the host honours it only for `rate-limited` (rounded up, at most 3600, `maxPluginRetryAfterSeconds`).
- `readonly stack?: string`: Where the error was made, when the sandbox records it.

Limits named above, from `policy/limits.json`:

- `maxPluginErrorMessageChars`: 200 characters
- `maxPluginRetryAfterSeconds`: 3600 seconds

## `host.log`

`host.log`: writes entries to the plugin's own log, at four levels. A method writes one entry and returns nothing (it does not wait). A non-string message is written as its JSON text, a missing one as an empty string; the message is cut to 2000 characters (`maxLogMessageChars`). Registered secrets are redacted.

Granted by: nothing (every plugin has it).

Limits named above, from `policy/limits.json`:

- `maxLogMessageChars`: 2000 characters

### `host.log.debug`

Writes a `debug` entry: detail for tracing a problem.

```ts illustrative
debug(message?: JsonValue, fields?: LogFields): void
```

### `host.log.info`

Writes an `info` entry: something that happened as expected.

```ts illustrative
info(message?: JsonValue, fields?: LogFields): void
```

### `host.log.warn`

Writes a `warn` entry: something unexpected that the plugin handled.

```ts illustrative
warn(message?: JsonValue, fields?: LogFields): void
```

### `host.log.error`

Writes an `error` entry: something that failed.

```ts illustrative
error(message?: JsonValue, fields?: LogFields): void
```

## `host.storage`

`host.storage`: the plugin's private key-value store (persists across restarts and updates, wiped on removal). Keys are 1 to 256 UTF-16 units (`maxStorageKeyChars`) without NUL or lone surrogates; 1 MiB in total (`pluginStorageQuotaBytes`), 1000 entries (`maxStorageEntries`). Failures reject with `plugin-fault` reasons `invalid-argument`, `storage-quota` or `host-error`.

Granted by: nothing (every plugin has it).

Limits named above, from `policy/limits.json`:

- `maxStorageKeyChars`: 256 characters
- `pluginStorageQuotaBytes`: 1048576 bytes
- `maxStorageEntries`: 1000

### `host.storage.get`

The stored value, or `null` when the key is absent.

```ts illustrative
get(key: string): Promise<JsonValue>
```

### `host.storage.set`

Stores a JSON value (nesting at most 32 levels, finite numbers). Resolves to `null`.

```ts illustrative
set(key: string, value: JsonValue): Promise<null>
```

### `host.storage.remove`

Removes the key; an absent key is ignored. Resolves to `null`.

```ts illustrative
remove(key: string): Promise<null>
```

### `host.storage.keys`

The stored keys in UTF-16 code unit order (at most 1000).

```ts illustrative
keys(): Promise<string[]>
```

## `host.settings`

`host.settings`: the user's value of each setting the manifest declares, or its declared default.

Granted by: nothing (every plugin has it).

### `host.settings.get`

The effective value, or `null` for a key the manifest does not declare.

```ts illustrative
get(key: string): Promise<SettingValue | null>
```

### `host.settings.all`

Every declared setting, in declaration order.

```ts illustrative
all(): Promise<{ readonly [key: string]: SettingValue; }>
```

### `host.settings.secret`

Since API 1.1. The stored value of a setting of type `secret`, or `null` when the user has not set it. `get` of a secret key gives `null` and `all()` leaves it out; the host keeps the value out of the log. A key that is undeclared or not of type `secret` rejects with `plugin-fault` reason `invalid-argument`. A plugin that declares API 1.0 does not have it: using it is a compile error naming API 1.1.

```ts illustrative
secret(key: string): Promise<string | null>
```

## `host.crypto`

`host.crypto`: secure random bytes and SHA-256, for every plugin, with no permission. Use it for every secret or unguessable value (an OAuth `state`, a PKCE verifier); `Math.random` is not a secure generator. Bytes are standard base64 text with padding, as in `host.fetch`; OAuth and PKCE want base64url without padding, so replace `+` with `-`, `/` with `_` and drop the trailing `=`. Neither call writes to the plugin's log. A bad argument rejects with `plugin-fault` reason `invalid-argument`.

Granted by: nothing (every plugin has it).

### `host.crypto.randomBytes`

The standard base64 text of `length` bytes from the platform's secure generator, made on the host side of the bridge: the plugin can neither seed nor read the generator. `length` is an integer from 1 to 1024 (`maxCryptoRandomBytes`); 32 bytes make a 43-character PKCE verifier once in base64url.

```ts illustrative
randomBytes(length: number): Promise<string>
```

Limits named above, from `policy/limits.json`:

- `maxCryptoRandomBytes`: 1024 bytes

### `host.crypto.sha256`

The standard base64 text of the 32-byte SHA-256 digest of `data`: a string, hashed as UTF-8 (a lone surrogate is refused), or `{ base64 }` with canonical standard base64 (padding required, no URL-safe alphabet). At most 64 KiB of input (`maxCryptoHashInputBytes`), refused from its length before hashing.

```ts illustrative
sha256(data: CryptoData): Promise<string>
```

Limits named above, from `policy/limits.json`:

- `maxCryptoHashInputBytes`: 65536 bytes

## `host.fetch`

`host.fetch(url, options?)`: one HTTPS request to a host on `permissions.network`. Resolves for every HTTP answer; rejects with a `PluginError` of code `network` (reasons in `NetworkReason`: offline, `domain-not-allowed`, `insecure-scheme`, `timeout`, ...) or `plugin-fault` reason `invalid-request`. At most 6 requests run at once per plugin (`fetchMaxConcurrent`), 5 redirects are followed (`fetchMaxRedirects`), the call fails with `timeout` after 20 seconds (`fetchDeadlineMs`), and a body over 2 MiB (`maxPluginValueBytes`) is refused with `response-too-large`.

Granted by: a network domain in `permissions.network`.

```ts illustrative
fetch(url: string, options?: FetchOptions<'text'> | null): Promise<FetchResponse<string>>
fetch(url: string, options: FetchOptions<'bytes'> & { readonly responseType: 'bytes'; }): Promise<FetchResponse<string>>
fetch(url: string, options: FetchOptions): Promise<FetchResponse<JsonValue>>
```

The form `fetch(url: string, options: FetchOptions): Promise<FetchResponse<JsonValue>>`: `responseType: 'json'`, or options whose `responseType` is only known at run time: the body is a JSON value (a string for the other types).

Limits named above, from `policy/limits.json`:

- `fetchMaxConcurrent`: 6
- `fetchMaxRedirects`: 5
- `fetchDeadlineMs`: 20000 milliseconds
- `maxPluginValueBytes`: 2097152 bytes

## `host.secureStorage`

`host.secureStorage`: a private store in the platform keychain, granted only with `permissions.secureStorage: true`. Keys are 1 to 64 characters of `A-Z a-z 0-9 _ -` (`maxSecureStorageKeyChars`), values strings of at most 8 KiB of UTF-8 (`maxSecureStorageValueBytes`), at most 32 entries (`maxSecureStorageEntries`). Failures reject with `plugin-fault` reasons `invalid-argument`, `storage-quota`, `secure-storage-unavailable` or `host-error`, or `rate-limited` reason `secure-storage-locked` (retry after 60 seconds, `secureStorageLockedRetryAfterSeconds`).

Granted by: `permissions.secureStorage: true`.

Limits named above, from `policy/limits.json`:

- `maxSecureStorageKeyChars`: 64 characters
- `maxSecureStorageValueBytes`: 8192 bytes
- `maxSecureStorageEntries`: 32
- `secureStorageLockedRetryAfterSeconds`: 60 seconds

### `host.secureStorage.get`

The stored string, or `null`.

```ts illustrative
get(key: string): Promise<string | null>
```

### `host.secureStorage.set`

Stores a string. Resolves to `null`.

```ts illustrative
set(key: string, value: string): Promise<null>
```

### `host.secureStorage.remove`

Removes the key. Resolves to `null`.

```ts illustrative
remove(key: string): Promise<null>
```

## `host.auth`

`host.auth`: exists only when the manifest declares the `account` capability (and so `permissions.signIn`). The host shows its own warning first for a plugin that is not first-party. `openSignIn` rejects with `auth-required` reason `cancelled` (the user closed the sheet), `sign-in-unavailable` or `sign-in-during-acquire` (always, while `acquire` runs), `rate-limited` reason `sign-in-busy` (another sheet is open), or `plugin-fault` reasons `invalid-argument` and `sign-in-domain-not-allowed`. Always send an OAuth `state` and a PKCE challenge and check `state` before using the code.

Granted by: the account capability (and `permissions.signIn`).

### `host.auth.openSignIn`

Opens the host-owned sign-in sheet. Its deadline is paused while the user waits, for at most 15 minutes per call. Never from `acquire`: the user confirmed the spend for the account that is signed in, so no sheet opens then.

```ts illustrative
openSignIn(options: SignInOptions): Promise<SignInResult>
```

### `host.auth.callbackUrl`

The only address that completes this plugin's sign-in sheet: send it to the store as the OAuth redirect address, as given. `golpo-plugin://callback/<plugin id>` in the store edition, `golpo-open-plugin://callback/<plugin id>` in the open edition. A string, not a function.

Type: `string`.

## Types

These types appear in the signatures above.

### `JsonPrimitive`

A JSON primitive. Numbers must be finite; the host refuses `NaN` and infinities.

```ts illustrative
type JsonPrimitive = string | number | boolean | null;
```

### `JsonValue`

A value that can cross the bridge: JSON. Nesting is at most 32 levels (`maxPluginValueDepth`), at most 5000 array items in one whole value (`maxPluginValueItems`) and 2 MiB of JSON text (`maxPluginValueBytes`); a larger value fails with `plugin-fault` reason `output-limit`. A property set to `undefined` is omitted; an `undefined` array element is refused.

Declare your own object shapes with `type` aliases: an `interface` has no implicit index signature and is not assignable to a JSON object.

```ts illustrative
type JsonValue = JsonPrimitive | readonly JsonValue[] | JsonObject;
```

Limits named above, from `policy/limits.json`:

- `maxPluginValueDepth`: 32
- `maxPluginValueItems`: 5000
- `maxPluginValueBytes`: 2097152 bytes

### `JsonObject`

A JSON object.

- `readonly [key: string]: JsonValue | undefined`

### `PluginErrorCode`

The five error codes. `auth-required`, `not-entitled`, `rate-limited` and `network` are not faults; `plugin-fault` means the plugin broke the contract or the sandbox limits and counts toward suspension.

The values are `auth-required`, `not-entitled`, `rate-limited`, `network`, `plugin-fault`.

### `AuthRequiredReason`

Reasons of `auth-required`: `cancelled` the user closed the sign-in sheet (a plugin may use it), `sign-in-unavailable` no sheet could be shown (the host's), `sign-in-during-acquire` `openSignIn` was called while `acquire` ran (the host's).

The values are `cancelled`, `sign-in-unavailable`, `sign-in-during-acquire`.

### `NotEntitledReason`

Reasons of `not-entitled`: `not-found` (a plugin may use it): the store no longer lists the title.

The values are `not-found`.

### `RateLimitedReason`

Reasons of `rate-limited`, all made by the host. A plugin gives none.

The values are `secure-storage-locked`, `queue-full`, `queue-wait`, `back-off`, `sign-in-busy`.

### `NetworkReason`

Reasons of `network`, all made by the host. A plugin gives none.

The values are `offline`, `insecure-scheme`, `domain-not-allowed`, `address-not-allowed`, `response-too-large`, `too-many-redirects`, `dns-failed`, `connect-failed`, `tls-failed`, `timeout`, `protocol-error`, `aborted`, `invalid-json`.

### `PluginFaultReason`

Reasons of `plugin-fault`, all made by the host. A plugin's own reason on a `plugin-fault` is dropped.

The values are `invalid-request`, `invalid-argument`, `storage-quota`, `host-error`, `secure-storage-unavailable`, `host-call-limit`, `invalid-descriptor`, `unsupported-cipher`, `invalid-output`, `invalid-method`, `sign-in-domain-not-allowed`, `exception`, `cpu-limit`, `timeout`, `memory-limit`, `output-limit`, `missing-entry-point`, `runtime-error`.

### `PluginErrorReasons`

The reasons each code can carry on an error a plugin can see (what the host made, or what the plugin made).

- `readonly 'auth-required': AuthRequiredReason`
- `readonly 'not-entitled': NotEntitledReason`
- `readonly 'rate-limited': RateLimitedReason`
- `readonly network: NetworkReason`
- `readonly 'plugin-fault': PluginFaultReason`

### `PluginErrorNoOptions`

Options of the `PluginError` constructor for a code that carries no reason and no retry hint.

- `readonly reason?: undefined`
- `readonly retryAfterSeconds?: undefined`

### `PluginErrorReasonOptions`

Options of a code whose plugin-made reason is `R`.

Type parameters: `R extends string`.

- `readonly reason?: R | undefined`
- `readonly retryAfterSeconds?: undefined`

### `PreparingDetail`

Since API 1.2. What a still-preparing `getDownload` answer may say about the preparation: where the files are being prepared and how far that is. Every member is optional and advisory: the host keeps a member only when it passes its rule and drops it otherwise (never an error), ignores unknown members, and shows what it kept only inside its own fixed sentences ("Sent to TorBox. Preparing: 42%"), never in a notification or a log.

- `readonly provider?: string | undefined`: Where the files are being prepared. Kept only when, after trimming, it is at most 40 characters (`maxPreparingProviderChars`) of one line with no control, bidi or zero-width character, contains no secret, and equals, character for character, the `label` of an option of one of this plugin's own `enum` settings.
- `readonly progress?: number | undefined`: The provider's own fraction done, from 0 to 1. Any other value (NaN, negative, above 1) means unknown.
- `readonly stage?: 'queued' | 'fetching' | 'finalising' | undefined`: How far the provider is: accepted and waiting, fetching the files, or copying them to its storage. `queued` with a `progress` above 0 means that the provider has a part of the files and has stopped because nobody shares the rest at the moment: the app says so ("Stopped at 93%"). Send no `progress` with `queued` for any other wait.

Limits named above, from `policy/limits.json`:

- `maxPreparingProviderChars`: 40 characters

### `PluginErrorRetryOptions`

Options of `rate-limited`: a retry hint, no reason, and (since API 1.2) a preparing detail.

Type parameters: `V extends string = ApiVersion`.

- `readonly reason?: undefined`
- `readonly retryAfterSeconds?: number | undefined`: Seconds before the host calls the same entry point again. Negative and non-finite values are dropped.
- `readonly preparing?: '1.2' extends Minors<V> ? PreparingDetail | undefined : NotInApiMinor<'preparing', '1.2', V>`: Since API 1.2. The detail of a still-preparing download: honoured only on a `getDownload` answer that also has `retryAfterSeconds`, ignored on every other entry point and code, and dropped for a plugin that declares an earlier API.

### `FetchMethod`

The methods the host allows. `CONNECT` and `TRACE` are refused. The host upper-cases the value first, so lower case is accepted.

The values are `DELETE`, `GET`, `HEAD`, `OPTIONS`, `PATCH`, `POST`, `PUT`.

### `FetchResponseType`

How `host.fetch` hands back the body.

The values are `text`, `json`, `bytes`.

### `FetchBody`

A request body: text (sent as UTF-8) or binary data as standard base64.

```ts illustrative
type FetchBody = string | {
    readonly base64: string;
};
```

### `FetchOptions`

Options of `host.fetch`. Only these four keys exist: any other key is refused with `plugin-fault` reason `invalid-request`.

Type parameters: `R extends FetchResponseType = FetchResponseType`.

- `readonly method?: FetchMethod | Lowercase<FetchMethod> | undefined`: Default `GET`.
- `readonly headers?: { readonly [name: string]: string; } | undefined`: Request headers, string values only. Two names that differ only in case are refused (`duplicate header name`), as are more than 64 (`fetchMaxRequestHeaders`). The host removes without an error `accept-encoding`, `connection`, `content-length`, `expect`, `host`, `http2-settings`, `keep-alive`, `te`, `trailer`, `transfer-encoding`, `upgrade` and every `proxy-*` name. `Cookie` is sent. On a redirect to another host only `accept`, `accept-language`, `if-match`, `if-modified-since`, `if-none-match`, `if-range`, `if-unmodified-since`, `range` and `user-agent` go along. Every other header is dropped, also when a later redirect returns to the first host. `User-Agent` (matched without case): a value of 1 to 256 printable ASCII characters (`fetchMaxUserAgentChars`) is sent unchanged on every hop. Without one, or with an empty, longer or non-printable-ASCII value, the host sends `Golpo/<app version> (plugin <plugin id>)`: an unusable value is replaced, the call does not fail. The host never sends the system client's own `User-Agent`. It applies to this plugin's `host.fetch` requests only.
- `readonly body?: FetchBody | undefined`: Never sent to another host. A redirect that would send it there (307 and 308, and 301 and 302 for methods other than `POST`) is not followed: its 3xx answer is returned.
- `readonly responseType?: R | undefined`: Default `text`.

Limits named above, from `policy/limits.json`:

- `fetchMaxRequestHeaders`: 64
- `fetchMaxUserAgentChars`: 256 characters

### `FetchResponse`

The answer of `host.fetch`. A 3xx that was not followed, a 4xx and a 5xx are returned, not thrown.

Type parameters: `Body`.

- `readonly status: number`: The HTTP status.
- `readonly headers: { readonly [name: string]: string; }`: Lower-case names; a repeated header is joined with `, `; `set-cookie` and `set-cookie2` are never included.
- `readonly url: string`: The final URL after redirects, without the fragment.
- `readonly body: Body`: By `responseType`: `text` the decoded text (ISO-8859-1, latin1 or US-ASCII `charset`, else UTF-8, no byte order mark); `json` the parsed value (`null` for an empty HEAD, 204, 205 or 304 body; invalid JSON rejects with `network` reason `invalid-json`); `bytes` standard base64 text.

### `SettingValue`

The effective value of a setting the manifest declares: a string (also an enum's option), a boolean or an integer.

```ts illustrative
type SettingValue = string | number | boolean;
```

### `CryptoData`

What `host.crypto.sha256` hashes: a string (as its UTF-8 bytes), or bytes as canonical standard base64 with padding.

```ts illustrative
type CryptoData = string | {
    readonly base64: string;
};
```

### `LogFields`

The structured part of a log entry: a JSON object of at most 4000 characters (`maxLogFieldsChars`) as JSON text; a larger or non-object `fields` is dropped.

```ts illustrative
type LogFields = JsonObject;
```

Limits named above, from `policy/limits.json`:

- `maxLogFieldsChars`: 4000 characters

### `SignInOptions`

The argument of `host.auth.openSignIn`. Any other key, or a second argument, is refused with `plugin-fault` reason `invalid-argument`.

- `readonly url: string`: The sign-in start URL: at most 4096 characters, `https` on port 443 without user info, and its host must be exactly one of `permissions.signIn` (no subdomain). Otherwise the call rejects with `plugin-fault` reason `sign-in-domain-not-allowed` and no sheet opens.
- `readonly captureCookies?: readonly string[] | null | undefined`: Cookie names to capture (at most 16 distinct RFC 6265 tokens of at most 256 characters). Absent, `null` or empty opens the platform's authentication session and `cookies` is empty; a list opens Golpo's isolated in-app web view and the named cookies are returned.

### `SignInCookie`

A cookie captured by a sign-in sheet.

- `readonly name: string`
- `readonly value: string`
- `readonly domain: string`: The `permissions.signIn` host the cookie is for.

### `SignInResult`

What `host.auth.openSignIn` resolves to, only when the page navigated to `host.auth.callbackUrl`.

- `readonly callbackUrl: string`: The callback URL with its query and fragment, as the page sent it.
- `readonly cookies: readonly SignInCookie[]`: Only the cookies asked for, on `permissions.signIn` hosts, at most 64. Always empty without `captureCookies`.

### `ApiMinorsUpTo`

For each API minor the SDK knows, the minors whose members it includes (itself and the earlier ones).

- `readonly '1.0': '1.0'`
- `readonly '1.1': '1.0' | '1.1'`
- `readonly '1.2': '1.0' | '1.1' | '1.2'`
- `readonly '1.3': '1.0' | '1.1' | '1.2' | '1.3'`
- `readonly '1.4': '1.0' | '1.1' | '1.2' | '1.3' | '1.4'`

### `ApiVersion`

A declared API minor the SDK has types for.

```ts illustrative
type ApiVersion = keyof ApiMinorsUpTo;
```

### `NotInApiMinor`

The type of a member that exists only in a later API minor than the plugin declared: using it is a compile error naming the member and the minor.

Type parameters: `Member extends string`, `Since extends string`, `Declared extends string`.

- `` readonly notInDeclaredApiMinor: `${Member} was added in API ${Since}; this plugin declares API ${Declared}` ``
