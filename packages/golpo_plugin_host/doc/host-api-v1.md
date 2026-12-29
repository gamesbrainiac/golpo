# Golpo plugin host API 1.0

This is the reference for plugin authors. It describes what a plugin
can call, what it must export, what it may return and which errors it
may throw.

Every fact here comes from the code on `main`, from
`openspec/changes/add-plugin-runtime/specs/plugin-host-api/spec.md`, or
from `openspec/changes/add-plugin-runtime/design.md`. Where the code and
a document disagree, this page follows the code. Where nothing says a
value, the page says "Not specified".

Status markers used below:

- **Not implemented yet in the host**: the spec names it, but the host
  has no handler or gateway method for it on `main`.

## 1. Overview and versioning

The host supports API 1.0, 1.1, 1.2, 1.3 and 1.4. This page is written for
1.0, and the parts added later are marked "Added in API 1.1", "Added in
API 1.2", "Added in API 1.3" or "Added in API 1.4". The host constant is
`hostSupportedApi` (major 1, minor 4) in
`packages/golpo_core/lib/src/plugins/api_compatibility.dart`.

### Declaring the version

A plugin declares its API version in `manifest.json` as the field
`apiVersion`. The value is `major.minor`, for example `"1.0"`. The
parser accepts only this pattern (`ApiVersion.tryParse` in
`packages/golpo_core/lib/src/plugins/versions.dart`):

```
^(0|[1-9]\d*)\.(0|[1-9]\d*)$
```

### Compatibility rule

The host calls `checkApiCompatibility` with the declared version
(`api_compatibility.dart`):

| Declared version compared with the host (1.4) | Result |
| --- | --- |
| Major 1, minor 0 to 4 (`1.0`, `1.1`, `1.2`, `1.3`, `1.4`) | Compatible |
| Major less than 1 | `package.api-unsupported` (a retired major; the plugin must be updated) |
| Major greater than 1 | `package.api-too-new` (the app must be updated) |
| Major 1, minor greater than 4 | `package.api-too-new` (the app must be updated) |

The plugin then runs with the version it declared. `host.apiVersion`
is that declared version as a string, so a plugin declaring `"1.0"`
reads `"1.0"`, even on an app that supports a newer minor.

### Versioning rules

These rules come from the spec ("Host API surface and versioning"):

- A minor version adds only optional members.
- Removals and semantic changes need a new major version.
- A plugin sees only the members that exist in the minor it declared.
  Each member has a `since` version in the host table
  (`packages/golpo_plugin_host/lib/src/services/host_api.dart`). In
  1.0 every member has `since` 1.0. `host.settings.secret` has
  `since` 1.1. API 1.2 adds no member: it adds the `preparing` option
  of a `rate-limited` error (5.1), which the host drops from a plugin
  that declares an earlier minor. API 1.3 adds no member either: it adds
  the network permission `"*"` (7.1), which is refused in a manifest that
  declares an earlier minor. API 1.4 adds the optional `tags` of an item
  (4.2), which the host drops from a plugin that declares an earlier
  minor.
- A security fix may refuse something that was possible before, for every
  minor at once. So far there are two: `host.auth.openSignIn` during
  `acquire` (section 3.6), and what a redirect to another host carries
  (section 3.4).
- Installation and launch refuse a plugin whose version is not
  compatible, before any member is granted.

## 2. Capabilities and entry points

A plugin declares capabilities in its manifest. Each capability
requires the entry points below. The names are copied from
`packages/golpo_core/lib/src/plugins/entry_points.dart` and
`plugin_manifest.dart`.

| Capability (manifest value) | Entry points the plugin must export |
| --- | --- |
| `search` | `search`, `getDetails` |
| `source` | `getDownload` |
| `account` | `signIn`, `signOut`, `getAccount`, `acquire` |
| `metadata` | `lookupMetadata` |
| `progress-sync` | `pushProgress`, `pullProgress` |
| `texts` | `searchTexts`, `getTextDownload` |

Every entry point is an exported async function. The host calls only
the entry points of the capabilities the plugin declares and the user
has not disabled. An entry point that is exported but not declared is
never called.

The host calls each entry point through `PluginGateway`
(`packages/golpo_plugin_host/lib/src/gateway/plugin_gateway.dart`).
The argument bounds below come from
`packages/golpo_plugin_host/lib/src/gateway/gateway_arguments.dart`.

The worked example for every entry point is the conformance fixture
`packages/golpo_plugin_host/test/fixtures/conformance/plugin.js`. The
excerpts below are copied from it.

### `search(query, page)`

- Arguments:
  - `query`: object `{ text, author?, narrator? }`. Each string is at
    most 256 characters (`maxGatewayQueryChars`). Each string must be
    unchanged by display text cleaning: no control, format or bidi
    characters, no line breaks, no leading or trailing spaces.
  - `page`: `null` for the first page, or the `nextPage` token of the
    previous page. A token is an opaque string of 1 to 512 characters
    (`ContractLimits.pageTokenMaxLength`).
- Returns: a search page. See section 4.1.
- Errors: any of the five error codes in section 5.

Not specified: whether an empty `text` is refused. The code comment
says the text must not be empty, but the check does not test for it.

Excerpt from the fixture:

```js
async function search(q, page) {
  const settings = await host.settings.all();
  const res = ensure(
    await call(
      'GET',
      '/search' +
        query({
          q: q.text,
          author: q.author,
          narrator: q.narrator,
          page: page,
```

### `getDetails(id)`

- Arguments: `id`, an opaque string of 1 to 256 characters
  (`ContractLimits.idMaxLength`).
- Returns: the details object. See section 4.3. The `id` in the result
  must equal the requested `id`, or the whole result is rejected with
  `id-mismatch`.
- Errors: `not-entitled` with reason `not-found` when the store no
  longer lists the id. Any other of the five codes.

Excerpt from the fixture:

```js
async function getDetails(id) {
  const res = ensure(
    await call('GET', '/books/' + encodeURIComponent(id), { token: await token() }),
    'getDetails'
  );
  const book = res.body;
  const details = itemOf(book);
```

### `getDownload(id)`

- Arguments: `id`, as for `getDetails`.
- Returns: a download descriptor. See section 4.8. The host checks it
  before any transfer.
- Errors: `not-entitled` when the user does not own the title. Any
  other of the five codes. The host itself may fail the call with
  `plugin-fault` reasons `invalid-descriptor` or `unsupported-cipher`
  (section 5).
- Deadline: 120 seconds (section 6).

Excerpt from the fixture:

```js
async function getDownload(id) {
  const settings = await host.settings.all();
  const res = ensure(
    await call(
      'GET',
      '/books/' + encodeURIComponent(id) + '/download' + query({ quality: settings.quality }),
```

### `signIn()`

- Arguments: none.
- Returns: nothing, or an account summary (section 4.5). The host
  accepts both. After it resolves, the host reads the account with
  `getAccount`.
- Errors: `auth-required`, for example with reason `cancelled` when the
  user closes the sheet (the spec's example). Any other of the five
  codes.
- Deadline: 120 seconds (section 6). The deadline is paused while the
  sign-in sheet of `host.auth.openSignIn` waits for the user, for at
  most 15 minutes per call (section 3.6).
- The usual body calls `host.auth.openSignIn` with an authorization URL
  whose redirect address is `host.auth.callbackUrl`, exchanges the
  returned `code` for tokens with `host.fetch`, and keeps the tokens in
  `host.secureStorage`.

### `signOut()`

- Arguments: none.
- Returns: nothing. The host ignores the result.
- Errors: any of the five codes. After `signOut` returns, fails or
  times out, the host wipes the plugin's secure storage
  (`PluginAccountService.signOut`). The wipe runs even when the plugin's
  own `signOut` failed, so a plugin cannot keep tokens the user asked to
  remove. `host.storage` and settings are kept.

Excerpt from the fixture:

```js
async function signOut() {
  const t = await token();
  if (t) {
    try {
      ensure(await call('POST', '/session/revoke', { token: t }), 'signOut');
```

### `getAccount()`

- Arguments: none.
- Returns: an account summary. See section 4.5.
- Errors: `auth-required` when the session has expired. Any other of
  the five codes.
- The host calls it after a sign-in, when it refreshes the account, and
  before and after every `acquire`. It compares each reported
  `creditBalance` with what the user confirmed (below).

Excerpt from the fixture:

```js
async function getAccount() {
  const t = await token();
  if (!t) return { signedIn: false };
  const res = ensure(await call('GET', '/account', { token: t }), 'getAccount');
  return {
    signedIn: true,
    displayName: res.body.name,
    creditBalance: res.body.credits,
    ownedCount: res.body.owned,
  };
}
```

### `acquire(id, method, options)`

- Arguments:
  - `id`: opaque id, as for `getDetails`.
  - `method`: the string `credit`. The host sends only the method the
    user confirmed. Any other value is refused by the host with
    `plugin-fault` reason `invalid-method` before the plugin is called.
  - `options`: object `{ confirmationToken }`, always given. The token
    is the host's record of one user confirmation: a random string of
    16 bytes encoded as 22 base64url characters with no padding
    (`spendConfirmationTokenBytes`). Its rules:
    - It is made only after the user taps the confirmation for this
      plugin, this title and this cost, and it is good for this one
      title of this one plugin only.
    - It is single-use. The host redeems it for one `acquire` call and
      never calls `acquire` again with the same token, whether the call
      succeeded or failed. It also expires 60 seconds after the user's
      tap (`spendConfirmationLifetime`). A retry that the user starts
      after a failed call goes through a new confirmation and carries a
      new token.
    - Use it as the store's idempotency key (for example as an
      `Idempotency-Key` header), so that a repeat of the same call, such
      as your own retry after a network error, can never charge twice.
      The fixture does this. Do not charge a call that has no token.
- Returns: `{ status }`, where `status` is `owned` or `pending`. See
  section 4.7.
- Errors: any of the five codes.
- Deadline: 120 seconds (section 6). The host never cancels an
  `acquire` that is running, because the spend may already have
  happened; it waits for the result or for the deadline.
- The host calls `acquire` only after the user confirms the title and
  cost. A plugin cannot charge a user through any other entry point.
- No sign-in: `host.auth.openSignIn` is refused while `acquire` runs
  (`auth-required` reason `sign-in-during-acquire`, section 3.6). When
  the session has expired or the store asks for a new sign-in, reject
  with `auth-required` before you charge, or let the host's error pass.
  The purchase ends, the app offers the sign-in, `signIn` runs, and the
  user confirms again. That confirmation has a new token. Throw
  `auth-required` only when nothing was charged.

**Cost and confirmation.** The cost the user confirms is the one the
plugin reported itself: the item's `availability` of `{ credits: n }`
(1 to 1000) and the `credit` method in `acquireMethods` of
`getDetails` (sections 4.2 and 4.3). The host shows its own sheet that
names the title, the plugin and the exact number of credits ("Use 1
credit for Dracula from Mock Store"). A title that does not show both
`credit` and a credit cost in its details cannot be confirmed, so
`acquire` is never called for it. The result of `acquire` cannot change
the cost (section 4.7). Charge exactly that cost, once, for that title.
Around every `acquire` the host also reads the balance with
`getAccount` and compares it with what the user confirmed (balance
monitoring, below).

Excerpt from the fixture:

```js
async function acquire(id, method, options) {
  if (method !== 'credit') {
    throw host.PluginError('plugin-fault', 'Only credit acquisition is supported');
  }
```

### `lookupMetadata(query)`

- Arguments: object `{ title, authors, isbn?, asin? }`.
  - `title`: at most 300 characters (`maxGatewayMetadataTitleChars`),
    unchanged by display text cleaning.
  - `authors`: a list of at most 20 names (`ContractLimits.maxPeople`).
    Each name is at most 200 characters
    (`maxGatewayMetadataPersonChars`).
  - `isbn`: an ISBN-10 or ISBN-13. Hyphens and spaces are allowed on
    input, and the host removes them before the call. ISBN-10 may end
    in `X`.
  - `asin`: exactly 10 letters or digits.
- Returns: a list of at most 10 candidates. See section 4.4.
- Errors: any of the five codes.

### `pushProgress(entries)`

- Arguments: a list `entries` of `{ bookId, positionSeconds,
  finished, updatedAt }`.
  - The list has 1 to 1000 entries (`ContractLimits.maxProgressEntries`).
    An empty list is never sent: the host returns `accepted: 0` and
    does not call the plugin.
  - `bookId` values are opaque ids and must be distinct in one call.
  - `positionSeconds` is a number from 0 to 31536000
    (`ContractLimits.maxDurationSeconds`).
  - `updatedAt` is sent as UTC ISO 8601 text, as Dart's
    `DateTime.toIso8601String` writes it. Its year must be from 1000
    to 2999.
  - The host sends only books acquired through this plugin.
- Returns: `{ accepted }`. See section 4.6.
- Errors: any of the five codes.

Excerpt from the fixture:

```js
async function pushProgress(entries) {
  const res = ensure(
    await call('PUT', '/progress', {
      token: await requireToken(),
```

### `pullProgress(since)`

- Arguments: `since`, either `null` (all entries) or the UTC ISO 8601
  text of the time after which entries are wanted. Its year must be
  from 1000 to 2999.
- Returns: a list of progress entries. See section 4.6.
- Errors: any of the five codes.

Excerpt from the fixture:

```js
async function pullProgress(since) {
  const res = ensure(
    await call('GET', '/progress' + query({ since: since }), { token: await requireToken() }),
    'pullProgress'
  );
```

### `searchTexts(query, page)`

- Arguments:
  - `query`: object `{ text, author?, language? }`. `text` and `author`
    follow the rules of `search`. `language`, when given, must be a BCP
    47 tag. The plugin receives it in canonical form.
  - `page`: as for `search`.
- Returns: a text search page. See section 4.9.
- Errors: any of the five codes. The host also reports `rate-limited`
  reason `back-off` and `network` reason `offline` (below). A bad
  argument (`query.text`, `query.author`, `query.language` or `page`)
  fails with `invalid-argument`, the reason naming the argument. The
  plugin is not called.
- Back-off: after a `rate-limited` answer, the host does not call
  `searchTexts` on that plugin again for `retryAfterSeconds`. With no
  value, the wait is 60 seconds (`gatewayDefaultBackoff`). A success
  lifts the back-off. A call during the wait fails with `rate-limited`
  reason `back-off`. Queue refusals do not start a back-off.
- Offline: when the host knows the device is offline, it reports
  `network` reason `offline` and does not call the plugin.
- The back-off and offline rules are kept per entry point. A back-off
  on `searchTexts` does not block `getTextDownload`.
- Paging: the host keeps no paging state. It does not guard against a
  plugin that returns the same `nextPage` forever; each call is passed
  through, so a caller must stop paging itself.

Excerpt from the fixture:

```js
async function searchTexts(q, page) {
  const res = ensure(
    await call(
      'GET',
      '/texts' + query({ q: q.text, author: q.author, language: q.language, page: page })
```

### `getTextDownload(id, format)`

- Arguments: `id` (opaque, as for `getDetails`), and `format`, one of
  `epub`, `mobi` or `txt`.
- Returns: a text download descriptor. See section 4.10.
- Errors: the plugin reports `not-entitled` reason `not-found` when the
  text does not have the requested format; the host passes it through.
  A bad `id` fails with `invalid-argument` reason `id` before the plugin
  is called. Any of the five codes. The back-off and offline rules of
  `searchTexts` apply to this entry point too, kept separately.
- Refresh: before a transfer, the host reuses the descriptor it has when
  it is for the requested format and either has no `expiresAt` or has
  more than 60 seconds left. Otherwise it calls `getTextDownload` again,
  at most 3 times
  (`maxTextDescriptorRefreshAttempts`). If every answer still needs a
  refresh, the host fails with gateway code `unavailable` reason
  `descriptor-expired`. A plugin does not see that code.

### Balance monitoring around `getAccount` and `acquire`

The host cannot see inside a store. It sees the `creditBalance` that
`getAccount` reports (section 4.5) and the costs the user confirmed.
The host's credit ledger (`credit_ledger.dart`) keeps, for each
plugin, the last balance it saw (the baseline) and the confirmed
spends it has not yet seen as a drop. Every successful `getAccount`
that reports a balance is compared with them, whether the app, the
account refresh or the host's own `acquire` sequence made the call.

**What the host does around `acquire`.** For every confirmed `acquire`
the host runs one sequence, and no other `getAccount` of that plugin
runs in between:

1. It calls `getAccount` and reconciles the balance (a drop since the
   last read is judged first).
2. It records the confirmed cost as an expected spend.
3. It calls `acquire` with the confirmation token.
4. It calls `getAccount` again, whatever `acquire` returned. A failed or
   timed-out `acquire` may still have charged.

A plugin therefore sees two `getAccount` calls around each `acquire`.
If the first read fails, times out or is rate limited, the host does not
call `acquire` at all and the user is asked again later (the host's own
reason is `balance-unavailable`; a plugin never sees it). If the first
read says `signedIn: false`, `acquire` is not called either. If the
first read shows an unexplained drop (below), the plugin is suspended
and `acquire` is not called. If the store reports no `creditBalance`,
`acquire` goes ahead unchecked and is only logged. A failed or empty
second read is not taken as a balance (never as zero); the expected
spend stays and the next successful read settles it.

**What the host compares.**

| What the host sees | What happens |
| --- | --- |
| The first balance, or the first after the user signs in or out through the host | It becomes the baseline. Nothing is compared |
| The same balance | Nothing |
| A higher balance (a refund, a monthly grant) | It becomes the new baseline and the host writes an info entry. It never raises an alert and never suspends |
| A drop that confirmed spends explain | Those credits are used up and the baseline follows. Nothing is raised |
| A drop smaller than the confirmed spend (the store bills late) | The rest stays expected for one hour (`creditLateBillingWindow`), counted from the confirmation. A later drop in that time uses it up. After that hour the unused part expires |
| A drop with no expected spend | The plugin is suspended and an alert is raised: "`<plugin name>` used N credits without your confirmation" |
| A drop larger than the expected spends | The plugin is suspended and an alert names the excess: "`<plugin name>` used N credits more than you confirmed" |
| No balance in the summary, or `signedIn: false` | Not compared. The baseline stays, so a plugin cannot hide a drop behind a signed-out answer |
| A failed read | Not a read at all. The baseline and the expected spends stay |

Each confirmed credit explains one credit of drop once, oldest
confirmation first. The sums count credits, so two confirmations of 1
and 2 credits explain a drop of up to 3.

**What a suspension means.** The plugin is switched off: the host does
not deliver any call to it, so it cannot see or answer anything. The
suspension has the reason `unexplained-credit-drop` and lasts until the
user turns the plugin back on, also after the app restarts. The host
writes an error entry about the drop to the plugin's log (numbers and
item ids only) and keeps the alert, at most 20 per plugin
(`maxCreditAlertsPerPlugin`). The alert tells the user to check the
store's purchase history; the user may have spent the credits on the
store's website or another device, and then turns the plugin back on.
The host cannot tell the two cases apart, so it suspends in both.

**What a plugin author must do to avoid a false alarm.**

- Report `creditBalance` in every signed-in `getAccount` answer, from
  the store's live account data, as an integer number of credits.
  Always the same unit and the same source. Do not report a cached,
  rounded or per-request different number. A missing balance switches
  the check off for that read.
- Charge exactly the cost the user confirmed, once, inside the
  `acquire` call, and key the charge with the confirmation token
  (section 2, `acquire`).
- Bill promptly. A balance that shows the charge within the `acquire`
  call is best. A store that bills late must still show it within one
  hour of the confirmation, or the drop is no longer explained and the
  plugin is suspended.
- Make no other spends. Do not buy, renew or top up through `host.fetch`
  from any entry point. Credits used outside a confirmed `acquire` look
  the same as a plugin that charges without asking.
- Let the host handle sign-in and sign-out. Switching the signed-in
  account inside the plugin without `signIn` is not seen by the host
  and compares two different accounts' balances.

**Limit of the check.** The balance is the plugin's own report. A
plugin that reports a constant balance while it spends is not detected
by this control. The control catches a plugin or a store that reports
honestly but spends more than the user confirmed.

## 3. The `host` object

The host gives each plugin one frozen `host` object. The spec says a
plugin that assigns a property to `host` has no effect on the host.
The member table is in
`packages/golpo_plugin_host/lib/src/services/host_api.dart`.

### 3.1 Member table

| Member | Kind | Since | Granted when |
| --- | --- | --- | --- |
| `host.apiVersion` | value | 1.0 | Always |
| `host.PluginError` | constructor | 1.0 | Always |
| `host.log.debug`, `host.log.info`, `host.log.warn`, `host.log.error` | fire-and-forget | 1.0 | Always |
| `host.fetch` | async | 1.0 | `permissions.network` lists at least one domain |
| `host.storage.get`, `host.storage.set`, `host.storage.remove`, `host.storage.keys` | async | 1.0 | Always |
| `host.secureStorage.get`, `host.secureStorage.set`, `host.secureStorage.remove` | async | 1.0 | `permissions.secureStorage` is `true` |
| `host.auth.openSignIn` | async | 1.0 | The `account` capability is declared |
| `host.auth.callbackUrl` | value (string) | 1.0 | The `account` capability is declared |
| `host.settings.get`, `host.settings.all` | async | 1.0 | Always |
| `host.crypto.randomBytes`, `host.crypto.sha256` | async | 1.0 | Always |

The one member added in API 1.1, `host.settings.secret`, is described
in section 3.8 and is not in this 1.0 table.

A member that is not granted does not exist on `host`. Reading it
gives `undefined`.

`host.auth.callbackUrl` is a read-only string, not a function
(section 3.6).

The table check (`HostApiSurface.problems()`) requires `apiVersion`,
`PluginError` and the four log members to exist since 1.0 for every
plugin.

### 3.2 `host.apiVersion`

A string, read-only. It is the plugin's declared API version, for
example `"1.0"`. See section 1.

### 3.3 `host.PluginError`

The error constructor. A plugin throws it to report a failure. See
section 5 for the codes and reasons.

```js
throw host.PluginError('not-entitled', 'This title is no longer available', {
  reason: 'not-found',
});
```

- Arguments:
  - `code`: a string. It must be one of the five codes in section 5.
    Other codes are reported as `plugin-fault`.
  - `message`: optional string. The host shows it as plain text, at
    most 200 characters.
  - `options`: optional object with `reason` (optional string) and
    `retryAfterSeconds` (optional number). `retryAfterSeconds` matters
    only for `rate-limited`.
- The shim accepts the call with or without `new`.
- Result: a `PluginError` that the plugin throws. The host reads the
  code, reason and retry value from the error it made, not from its
  properties.

### 3.4 `host.fetch(url, options)`

Makes one HTTPS request to a host on the plugin's network allowlist.
The host also enforces the rules listed below.

**Arguments**

- `url`: a string. It must be `https` and its host must match
  `permissions.network` (section 7). Otherwise the call rejects with
  `network` reason `domain-not-allowed` (or `insecure-scheme` for
  plain HTTP) and no connection is made.
- `options`: optional object. Only these keys are allowed. Any other
  key is refused with `plugin-fault` reason `invalid-request`.
  - `method`: a string. The default is `GET`. Allowed methods (in
    upper case): `DELETE`, `GET`, `HEAD`, `OPTIONS`, `PATCH`, `POST`,
    `PUT`. `CONNECT` and `TRACE` are refused. The value is changed to
    upper case before the check.
  - `headers`: an object of string values. Two names that differ only
    in case are refused (`duplicate header name`). More than 64 headers
    are refused (`fetchMaxRequestHeaders`).
  - `body`: a string (sent as UTF-8), or the object `{ "base64": "..." }`
    for binary data. Any other shape is refused.
  - `responseType`: `text` (the default), `json` or `bytes`. Any other
    value is refused.

**Headers the host removes or refuses**

The host removes these headers without an error (`hostOwnedHeaders`
in `packages/golpo_plugin_host/lib/src/services/secure_http_client.dart`):
`accept-encoding`, `connection`, `content-length`, `expect`, `host`,
`http2-settings`, `keep-alive`, `te`, `trailer`, `transfer-encoding`,
`upgrade`. Every name that starts with `proxy-` is also removed.

`Cookie` set by the plugin is sent. The host drops it on a redirect to
another host.

**User-Agent**

A plugin may set its own `User-Agent` in `headers`. The name is matched
without case (`user-agent`, `User-Agent`); two spellings of it in one
request are refused with `plugin-fault` reason `invalid-request`
(`duplicate header name`), like any other repeated header.

- The host sends the plugin's value unchanged when it is 1 to 256
  characters (`fetchMaxUserAgentChars`) and every character is
  printable ASCII, from space (0x20) to `~` (0x7E). It does not trim,
  rewrite or extend the value.
- The host sends the default `Golpo/<app version> (plugin <plugin id>)`
  when the plugin sets none. It also sends the default when the plugin's
  value is empty, longer than 256 characters, or has any control
  character or non-ASCII character. An unusable value is replaced, not
  refused: the call does not fail and nothing is logged.
- The host never sends the system HTTP client's own `User-Agent`. Every
  request carries exactly one `User-Agent`, and the same value goes on
  every redirect hop.
- A plugin's `User-Agent` applies to its own `host.fetch` requests
  only.

**Result**

The call resolves to an object:

| Field | Type | Meaning |
| --- | --- | --- |
| `status` | number | The HTTP status. A 3xx that was not followed, a 4xx and a 5xx are returned, not thrown |
| `headers` | object | Lower-case names. A repeated header is joined with `, `. `set-cookie` and `set-cookie2` are never included |
| `url` | string | The final URL after redirects, without the fragment |
| `body` | string, JSON value, or base64 string | Depends on `responseType` (below) |

`body` by `responseType`:

- `text`: decoded with the `charset` of `Content-Type` when it is
  ISO-8859-1, latin1 or US-ASCII. Otherwise UTF-8. Malformed bytes
  become U+FFFD. A leading byte order mark is removed.
- `json`: the parsed value. Invalid JSON rejects with `network` reason
  `invalid-json`. An empty body of a HEAD request, or a 204, 205 or 304
  response, gives `null`.
- `bytes`: standard base64 text of the body.

The host asks for `Accept-Encoding: gzip` and delivers the body
decompressed. A gzip body must be one complete gzip member whose
trailer matches the CRC-32 and length of the decoded bytes. A body cut
short, without its trailer, with a wrong trailer, with data after it or
made of several members makes the call reject with `network` reason
`protocol-error`; it never resolves with part of a body. So does a body
shorter than its `Content-Length`, and a chunked body without its last
chunk. An empty
gzip body is accepted only for HEAD, 204 and 304 responses, or with
`Content-Length: 0`. Any other `Content-Encoding` is a `protocol-error`.

**Errors**

Each error is a `network` error, except `invalid-request`, which is a
`plugin-fault`. Reasons are listed in section 5.

**Limits**

- Response size: the spec sets 10 MB. In practice the host caps the
  body at 2 MiB, the bridge limit (`maxPluginValueBytes`). See the
  known gap in section 6.
- Deadline: 20 seconds for the whole call, including waiting for a
  slot, every redirect and the body (`fetchDeadline`).
- Concurrency: 6 requests in flight per plugin (`fetchMaxConcurrent`).
  More wait in order for a slot.
- Redirects: 5 at most (`fetchMaxRedirects`). Each hop is checked
  against the allowlist and the HTTPS rule. The first hop that fails
  rejects with `domain-not-allowed`. On a redirect to another host the
  host sends only these headers of the plugin: `Accept`,
  `Accept-Language`, `User-Agent`, `Range` and the conditional headers
  (`If-*`). It never sends the request body to another host: a redirect
  that would (307 and 308, and 301 and 302 for methods other than
  `POST`) is not followed, and its 3xx answer is returned.
- Addresses: the host refuses connections to loopback, link-local,
  private, CGNAT, multicast and unspecified addresses. This includes
  such IPv4 addresses inside IPv4-mapped IPv6 or NAT64 addresses. It
  reports `address-not-allowed`.
- Cookies: kept in a jar private to the plugin, and wiped with it.

**Example**

Copied from the fixture. Each call sets the `User-Agent` and the body
as JSON:

```js
const init = { method: method, headers: headers };
if (options.body !== undefined) {
  headers['Content-Type'] = 'application/json';
  init.body = JSON.stringify(options.body);
}
// Text, parsed here: an error page that is not JSON must not look like a
// broken host.
const res = await host.fetch(API + path, init);
```

### 3.5 `host.storage`

A private key-value store for the plugin. It persists across restarts
and plugin updates. It is wiped when the plugin is removed. The plugin
id always comes from the verified manifest.

| Member | Arguments | Result |
| --- | --- | --- |
| `host.storage.get(key)` | `key`: string | The stored value (any JSON value), or `null` when the key is absent |
| `host.storage.set(key, value)` | `key`: string; `value`: any JSON value | `null` |
| `host.storage.remove(key)` | `key`: string | `null`. An absent key is ignored |
| `host.storage.keys()` | none | An array of the stored keys, in UTF-16 code unit order (at most 1000) |

Key rules (`packages/golpo_plugin_host/lib/src/services/plugin_storage_service.dart`):

- A string of 1 to 256 UTF-16 code units (`maxStorageKeyChars`). It is
  case-sensitive.
- No NUL character and no lone surrogate.

Value rules:

- Any JSON value. Nesting is at most 32 levels (`maxPluginValueDepth`).
- Non-finite numbers and lone surrogates in strings are refused.

Quota:

- The plugin may store at most 1 MiB (`pluginStorageQuotaBytes`) in
  total. An entry counts the UTF-8 bytes of its key, plus the UTF-8
  bytes of its value as compact JSON, plus 64 bytes
  (`storageEntryOverheadBytes`).
- At most 1000 entries (`maxStorageEntries`).
- A `set` that would go over either limit fails and changes nothing.
  Replacing a value counts only the difference.

**Errors**

- `plugin-fault`, reason `invalid-argument`: wrong argument count or
  types, a bad key, or a bad value.
- `plugin-fault`, reason `storage-quota`: the quota or entry limit is
  reached.
- `plugin-fault`, reason `host-error`: the store failed. The message
  is generic.

**Example**

```js
await host.storage.set('searchCount', searches);
```

### 3.6 `host.auth`

`host.auth` exists only for plugins that declare the `account`
capability (and so `permissions.signIn`, section 7.2). For any other
plugin `host.auth` is `undefined`. The service is
`packages/golpo_plugin_host/lib/src/services/sign_in_service.dart`; the
sheet is the app's (`app/lib/features/plugins/sign_in/`).

**`host.auth.callbackUrl`** is a read-only string: the only address that
completes a sign-in sheet of this plugin. Send it to the store as the
OAuth redirect address.

| Edition | `host.auth.callbackUrl` |
| --- | --- |
| store | `golpo-plugin://callback/<plugin id>` |
| open | `golpo-open-plugin://callback/<plugin id>` |

For example `golpo-open-plugin://callback/org.example.store`. A plugin
id is lower-case ASCII letters, digits, dots and hyphens, so it needs
no encoding and the address is a valid URL for every id. Each flavour
registers only its own scheme, and ids are unique, so two installed
flavours, or two plugins, never receive each other's callbacks. Read
the value at run time and send it as given; do not build it yourself.

Both editions install any plugin, so register **both** addresses with the
store. With only one, sign-in fails in the other edition.

**What counts as the callback.** A navigation completes the sheet only
when it is exactly your address, optionally followed directly by a
query (`?...`) or a fragment (`#...`):

- The scheme and the `callback` host compare without case. The plugin
  id compares exactly.
- No user info, no port, no other host, no extra path (`/<id>/x` and a
  trailing slash do not match), and no percent-encoded spelling of the
  id.
- No space, control character, backslash or non-ASCII character
  anywhere, and at most 8192 characters (`signInMaxCallbackUrlChars`).
- Another plugin's address, the other flavour's scheme and look-alikes
  do not complete your sheet. In the in-app web view such a navigation
  is refused and the sheet stays open; the user can still cancel. A
  callback address is accepted only from the main page, never from an
  embedded frame.
- If a platform session hands back an address that is not exactly
  yours, the host does not return it: the call ends with
  `auth-required` reason `cancelled`.

**`host.auth.openSignIn({ url, captureCookies })`** opens a host-owned
sign-in sheet and resolves with `{ callbackUrl, cookies }`.

- Arguments: one object whose only keys are `url` and `captureCookies`.
  Any other key, a second argument or a wrong type is refused with
  `plugin-fault` reason `invalid-argument`.
  - `url`: a string of at most 4096 characters (`signInMaxUrlChars`).
    It must be `https`, on port 443, without userinfo, and its host
    must be exactly one of `permissions.signIn` (no subdomain, no
    wildcard). Otherwise the call rejects with `plugin-fault` reason
    `sign-in-domain-not-allowed` and no sheet opens.
  - `captureCookies` (optional): a list of at most 16 distinct cookie
    names (`signInMaxCookieNames`), each an RFC 6265 token of at most
    256 characters. The names apply to every `permissions.signIn` host.
- Two kinds of sheet:
  - No `captureCookies` (absent, `null` or empty): the platform's
    authentication session (ASWebAuthenticationSession on iOS, a Custom
    Tab on Android). The page runs in the system browser; Golpo never
    sees it. `cookies` is always empty.
  - `captureCookies` given: Golpo's isolated in-app web view. Its data
    store is wiped before and after every sheet and is never shared with
    the browser or other plugins. It has no JavaScript channel, injected
    script or message handler, and a host-drawn domain bar shows the
    page's domain at all times. Navigation is `https` only; the page may
    move to another domain (an identity provider), which the domain bar
    shows. Downloads, pop-up windows, other URL schemes, camera,
    microphone and location requests, HTTP authentication dialogs and
    invalid certificates are refused.
- Result, only when the page navigates to this plugin's
  `host.auth.callbackUrl` (the rules above):
  - `callbackUrl`: that URL with its query and fragment, as the page
    sent it.
  - `cookies`: a list of `{ name, value, domain }`, only for the names
    you asked for and only on your `permissions.signIn` hosts (`domain`
    is that host), one per name and host, at most 64
    (`signInMaxCapturedCookies`). A cookie whose value has a character
    that RFC 6265 does not allow, or whose name and value together are
    over 4096 UTF-8 bytes (`cookieMaxNameValueBytes`), is left out
    without an error. `HttpOnly` and `Secure` cookies are included. The
    cookies are also put in your cookie jar, so `host.fetch` sends them.
    Always empty when you asked for no cookie (system session).
  - Nothing else: no page content, no other cookie, no other URL, never
    what the user typed.
- Errors (none of them is a plugin fault, and none counts toward
  suspension):
  - The user closed the sheet: `auth-required` reason `cancelled`.
    The same code ends a call whose sheet returned an address that is
    not your callback.
  - No sheet could be shown (no window, the platform session failed to
    start): `auth-required` reason `sign-in-unavailable`.
  - The call was made during `acquire`: `auth-required` reason
    `sign-in-during-acquire`. No warning and no sheet opens, whatever
    the arguments are. The user confirmed the spend for the account that
    is signed in, and a sheet could put another account in its place.
    This holds for every `acquire` and every plugin, whatever
    `apiVersion` it declares (section 2, `acquire`).
  - Another sign-in sheet or unverified-plugin warning is open. There is
    one at a time in the whole app, for all plugins. A second request is
    refused at once, not queued, so a plugin cannot stack sheets:
    `rate-limited` reason `sign-in-busy`, retry after 1 second.
  - A bad argument: `plugin-fault` reason `invalid-argument`, or
    `sign-in-domain-not-allowed` for a URL outside your sign-in domains
    (above). No sheet opens for either.
  - If the call itself is cancelled while the sheet is open (the app
    cancelled it, or the 15 minute cap below), the sheet closes and the
    call is stopped. Your code is not resumed.
- Time: the call's deadline is paused while the warning or the sheet
  waits for the user. The wait is capped at 15 minutes per call
  (`pluginUserWaitCap`), counted over all its sheets together. At the
  cap the sheet closes and the call is cancelled (not a fault). The
  deadline continues from the time that was left; your code still runs
  under the call's CPU budget meanwhile.
- Secrets: the callback URL, its parameter values and every captured
  cookie value are hidden in your logs.

**The sign-in warning for unverified plugins.** The host shows its own
warning before every sign-in sheet of a plugin that is not first-party,
that is, one signed by another key or not signed (trust level
`unverified`). The decision is the host's, from the plugin's install
record, and it fails safe: a missing or unreadable record counts as
unverified.

- What the user sees: a sheet titled "Unverified plugin" that says Golpo
  has not verified your plugin (named by its manifest `name`, cleaned as
  on the consent screen), cannot confirm who made it or what it does
  with the account, and that your plugin will see the account the user
  signs in to on the site named. The site is the registrable domain of
  the `url` you passed, with its host in brackets when that differs.
  It has "Continue to sign in" and Cancel. Cancel has the focus when the
  sheet opens, and "Continue to sign in" can be tapped only after 600
  milliseconds. Nothing else of yours, and nothing from a web page,
  appears on it.
- When: every time `host.auth.openSignIn` is called by such a plugin,
  after the arguments were checked and before any page is loaded. The
  sign-in sheet opens only after "Continue to sign in". There is no
  "do not show again". First-party plugins are never warned.
- What a plugin cannot do: no argument, setting or manifest field
  suppresses it, and your code cannot detect it. Cancel, back, a swipe,
  the app going to the background or the call ending close the warning
  and end the call as `auth-required` reason `cancelled`, exactly like
  closing the sheet. A warning that cannot be shown ends the call like a
  sheet that cannot be shown (`sign-in-unavailable`). The time the user
  spends on the warning counts as waiting for the user (above).

**Your part of the security.** A Custom Tab returns the callback through
the system: on Android another app can register the same custom scheme
and, rarely, be offered the redirect. Always send an OAuth `state` and a
PKCE `code_challenge`, and check `state` before you use `code`. Make
both from `host.crypto` (section 3.10), never from `Math.random`.

```js
// host.crypto gives standard base64; OAuth and PKCE (RFC 7636) want
// base64url without padding.
function base64url(b64) {
  return b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function signIn() {
  const state = base64url(await host.crypto.randomBytes(16));
  // 32 random bytes give a 43-character verifier, as RFC 7636 asks.
  const verifier = base64url(await host.crypto.randomBytes(32));
  const challenge = base64url(await host.crypto.sha256(verifier));
  const r = await host.auth.openSignIn({
    url: 'https://login.example.org/authorize?' + query({
      response_type: 'code',
      client_id: 'golpo',
      redirect_uri: host.auth.callbackUrl,
      state: state,
      code_challenge: challenge,
      code_challenge_method: 'S256',
    }),
  });
  // The sandbox has no URL or URLSearchParams: read the query yourself.
  if (queryParam(r.callbackUrl, 'state') !== state) {
    throw new host.PluginError('auth-required', 'Sign-in was interrupted');
  }
  // exchange queryParam(r.callbackUrl, 'code') and the verifier with host.fetch
}

function query(params) {
  return Object.keys(params)
    .map((k) => encodeURIComponent(k) + '=' + encodeURIComponent(params[k]))
    .join('&');
}

function queryParam(url, name) {
  const q = url.indexOf('?');
  if (q < 0) return null;
  const end = url.indexOf('#', q);
  const pairs = url.slice(q + 1, end < 0 ? url.length : end).split('&');
  for (const pair of pairs) {
    const eq = pair.indexOf('=');
    const key = decodeURIComponent((eq < 0 ? pair : pair.slice(0, eq)).replace(/\+/g, ' '));
    if (key === name) {
      return eq < 0 ? '' : decodeURIComponent(pair.slice(eq + 1).replace(/\+/g, ' '));
    }
  }
  return null;
}
```

### 3.7 `host.secureStorage`

Granted only when `permissions.secureStorage` is `true`. A private
store in the platform keychain or keystore. Values are strings.

| Member | Arguments | Result |
| --- | --- | --- |
| `host.secureStorage.get(key)` | `key`: string | The stored string, or `null` |
| `host.secureStorage.set(key, value)` | `key`: string; `value`: string | `null` |
| `host.secureStorage.remove(key)` | `key`: string | `null` |

Rules (`packages/golpo_plugin_host/lib/src/services/secure_storage_service.dart`):

- Keys are 1 to 64 characters (`maxSecureStorageKeyChars`), made only of
  `A-Z`, `a-z`, `0-9`, `_` and `-`. The code rule is stricter than the
  spec, which sets no key rule.
- A value is a string of at most 8 KiB (`maxSecureStorageValueBytes`,
  8192 bytes of UTF-8).
- At most 32 entries (`maxSecureStorageEntries`). Overwriting an
  existing key does not add an entry.

**Errors**

- `plugin-fault`, reason `invalid-argument`: bad arguments, key or value.
- `plugin-fault`, reason `storage-quota`: the value is over 8 KiB, or
  this would be the 33rd entry.
- `rate-limited`, reason `secure-storage-locked`: the keychain is
  locked (before the first unlock after a restart). The retry hint is
  60 seconds (`secureStorageLockedRetryAfterSeconds`).
- `plugin-fault`, reason `secure-storage-unavailable`: no secure store
  on this device.
- `plugin-fault`, reason `host-error`: the store failed.

The spec says a value must not be in backups that leave the device, and
that another plugin cannot read it. The code stores each key as
`golpo.plugin.<plugin id>.<key>`.

**Example**

```js
await host.secureStorage.set('accessToken', res.body.accessToken);
```

### 3.8 `host.settings`

Returns the user's value of each setting the manifest declares. The
declaration is in section 7.

| Member | Arguments | Result |
| --- | --- | --- |
| `host.settings.get(key)` | `key`: string | The effective value, or `null` for an undeclared key |
| `host.settings.all()` | none | An object of key to effective value, for every declared setting, in declaration order |

- A stored user value is used only when it fits the declared type. A
  string setting takes a string. A boolean setting takes a boolean. An
  integer setting takes an integer. An enum setting takes one of its
  declared options. Otherwise the declared default is used.
- The spec says an undeclared key gives `undefined`. A host result is
  JSON and cannot carry `undefined`, so the host gives `null`.

**Errors**: `plugin-fault`, reason `invalid-argument`, for a wrong
argument shape. `host-error` when the store fails.

**Example**

```js
const settings = await host.settings.all();
```

#### Added in API 1.1: `host.settings.secret`

A plugin that declares `apiVersion` `1.1` or later may declare a setting
of type `secret` and read it with `host.settings.secret(key)`. A plugin
that declares 1.0 does not have the member.

| Member | Arguments | Result |
| --- | --- | --- |
| `host.settings.secret(key)` | `key`: string, a declared setting of type `secret` | The string the user entered, or `null` when it is not set |

- The host keeps the value in the platform keychain, never in the
  settings table, a backup, a log or an exported plugin log. It
  deletes the value when the plugin is removed, and when an update drops
  the setting or changes its type.
- `host.settings.get(key)` gives `null` for a secret key, and
  `host.settings.all()` leaves it out.
- The host registers the value for log redaction when it hands it over.
  A value shorter than 6 characters is not matched by redaction.
- A key that is undeclared or not of type `secret` fails with
  `plugin-fault`, reason `invalid-argument`.
- A file URL in a descriptor that contains a registered secret is
  transferred with its allowed hosts narrowed to the URL's own
  registrable domain.

```js
const key = await host.settings.secret('providerApiKey');
```

### 3.9 `host.log`

Four members: `host.log.debug`, `host.log.info`, `host.log.warn`,
`host.log.error`. Each call writes one entry to the plugin's own log.
The call does not wait for an answer and gives the plugin no value.

Arguments: `message` (the first argument), and `fields` (an optional
object).

- A non-string `message` is written as its JSON text. A missing
  message is written as an empty string.
- `message` is cut to 2000 characters (`maxLogMessageChars`). A cut
  message ends in an ellipsis.
- `fields` must be an object. Its JSON text must be at most 4000
  characters (`maxLogFieldsChars`). Larger or non-object `fields` are
  dropped, and the message gets the text ` [fields omitted]`.
- At most 200 entries per call (`maxLogEntriesPerCall`). Further
  entries are dropped and counted.
- The host redacts registered secrets, such as keys, tokens and
  authorization headers, before storage, again when the entry is
  written, and whenever the log is read or exported. A value logged
  before the host registered it (for example a header value logged in
  the same call that returns it in a download descriptor) is hidden
  too.
- The store keeps at most 1000 entries per plugin
  (`maxLogEntriesPerPlugin`) and at most 512 KiB
  (`maxLogBytesPerPlugin`).

**Example**

```js
host.log.debug(method + ' ' + path.split('?')[0], { status: res.status });
```

### 3.10 `host.crypto`

Secure random bytes and SHA-256. Every plugin has `host.crypto`; it
needs no permission. The service is
`packages/golpo_plugin_host/lib/src/services/plugin_crypto_service.dart`.
Use it for anything secret or unguessable (an OAuth `state`, a PKCE
verifier, a nonce). `Math.random` is not a secure generator and stays
as the engine provides it.

**Bytes are standard base64 text** with padding (RFC 4648 section 4),
the same form `host.fetch` uses for binary data (section 3.4). OAuth and
PKCE use base64url without padding: replace `+` with `-` and `/` with
`_`, and drop the trailing `=` (the example in section 3.6).

| Member | Arguments | Result |
| --- | --- | --- |
| `host.crypto.randomBytes(length)` | `length`: an integer from 1 to 1024 (`maxCryptoRandomBytes`) | The base64 text of `length` random bytes |
| `host.crypto.sha256(data)` | `data`: a string, or `{ base64: "..." }` for bytes | The base64 text of the 32-byte SHA-256 digest |

`host.crypto.randomBytes`:

- The bytes come from the platform's secure generator, on the host side
  of the bridge (Dart's `Random.secure`, which reads the operating
  system's generator). Nothing of the JavaScript engine is used, and
  the plugin can neither seed the generator nor read its state. Two
  calls, and two runtimes of the same plugin, never share output.
- A `length` that is not an integer (`1.5`, `"32"`, `null`), is below 1
  or is above 1024 is refused.

`host.crypto.sha256`:

- A string is hashed as its UTF-8 bytes. A string with a lone surrogate
  has no UTF-8 form and is refused.
- `{ base64: "..." }` is hashed as the decoded bytes. The object has
  exactly that one key, and the text must be canonical standard base64:
  padding is required, the URL-safe alphabet and whitespace are refused,
  and the unused bits of the last character must be zero. `randomBytes`
  output is always accepted.
- The input may be at most 64 KiB (`maxCryptoHashInputBytes`, 65536
  bytes: the UTF-8 bytes of a string or the decoded bytes). A larger
  input is refused from its length, before it is hashed.
- Known answers: `""` gives
  `47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=`, `"abc"` gives
  `ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=`. The PKCE example of
  RFC 7636 appendix B, verifier
  `dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk`, gives
  `E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw+cM=`, which is the
  challenge `E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM` in base64url.

Both are async host calls like the others: each counts against the
call's host requests in flight (`maxHostCallsInFlight`) and its
deadline. Neither writes anything to the plugin's log, and no error
message contains the input or the output.

**Errors**: `plugin-fault`, reason `invalid-argument`, for a wrong
argument count or type, a `length` out of range, malformed base64 or an
input over 64 KiB.

**Example**

```js
const nonce = await host.crypto.randomBytes(16);
const digest = await host.crypto.sha256({ base64: nonce });
```

## 4. Data shapes

Every result an entry point returns is checked by the host before the
app uses it. The validators are in
`packages/golpo_core/lib/src/plugins/contracts/`.

Two kinds of rule apply.

- **Whole-result rejection.** The host refuses the whole result and
  reports `plugin-fault` with reason `invalid-output`. For a
  descriptor, the reason is `invalid-descriptor`, or
  `unsupported-cipher` for a content key.
- **Item or field drop.** The host drops one list item or one optional
  field, and logs the drop. Up to 100 issues are kept per result
  (`ContractLimits.maxReportedIssues`).

Strings are display text. The host removes control characters, bidi
controls, zero-width and format characters, line separators, and
unpaired surrogates. Tabs and line breaks become spaces. A string is
checked after that cleaning.

Ids are not cleaned. An id is accepted only when cleaning would not
change it. An id is 1 to 256 characters (`idMaxLength`).

Numbers that must be integers must be exact integers within
±(2^53 - 1). Integral values such as `3600.0` are accepted.

### 4.1 Search page

`search` returns `{ items, nextPage? }`
(`packages/golpo_core/lib/src/plugins/contracts/book_item.dart`).

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `items` | list of items (section 4.2) | Yes | At most 100 valid items (`maxSearchItems`) | A missing or non-list `items` rejects the whole result. More than 100 valid items keeps the first 100 and logs `too-many` |
| `nextPage` | string | No | An opaque string of 1 to 512 characters (`pageTokenMaxLength`) | Dropped. Paging ends |

A duplicate item `id` drops the later item.

### 4.2 Item

Used by `search` items, and as the base of details (section 4.3) and
metadata candidates (section 4.4).

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `id` | string | Yes | Opaque, 1 to 256 characters | Item dropped |
| `title` | string | Yes | Display text, at most 300 code points (`titleMaxLength`) | Item dropped |
| `authors` | list of strings | Yes | At most 20 names (`maxPeople`); each name is display text of at most 200 code points (`personNameMaxLength`) | Missing or non-list: item dropped. A bad name is dropped alone. Names beyond 20 are cut and logged |
| `narrators` | list of strings | No | Same as `authors` | Bad names dropped alone. An invalid list is treated as absent |
| `durationSeconds` | integer | No | 0 to 31536000 (`maxDurationSeconds`) | Dropped, item kept |
| `coverUrl` | string (URL) | No | HTTPS, printable ASCII, at most 2048 characters (`urlMaxLength`), no user info, default port, a public-looking host | Dropped, item kept |
| `availability` | see below | Yes | See below | Item dropped |
| `tags` | list of strings | No | Added in API 1.4, see below. At most 3 tags (`maxItemTags`) of at most 16 code points (`itemTagMaxLength`) | A bad tag is dropped alone. Tags beyond 3 are cut and logged. The item is always kept |

`availability` is one of:

- `"owned"`
- `"free"`
- `{ "credits": n }`, where `n` is an integer from 1 to 1000
  (`maxCredits`). `0` is refused.

A price is refused. Any object with a `price` key gives the item
`unsupported-availability` and the item is dropped. An unknown string
drops the item.

The host does not require a cover URL to be on the allowlist.

#### Added in API 1.4: `tags`

The plugin's own words about the title, such as `M4B`
(`packages/golpo_core/lib/src/plugins/contracts/item_tags.dart`). They
are cleaned like every display text and shown beside the host's badges
in another style. A tag is dropped, never cut, with one of these
reasons:

- `wrong-type`, `empty` or `too-long`.
- `price-tag`: it has a currency sign, a currency name or code, the word
  `price`, or is a bare amount such as `9.99`.
- `reserved-tag`: it reads `Play`, `Owned`, `In library`,
  `In your library`, `Free` or `Free text`, or has the word `credit` or
  `credits`. Case, punctuation, combining marks and full-width letters
  do not matter.
- `duplicate-tag`: the item already has it, ignoring case.

From a plugin that declares an `apiVersion` below `1.4` the whole field
is dropped with `needs-newer-api`. The tags of details and metadata
candidates pass the same check and are not shown.

**Example** (copied from the fixture):

```js
function itemOf(book) {
  return {
    id: book.id,
    title: book.title,
    authors: book.authors,
    narrators: book.narrators,
    durationSeconds: book.durationSeconds,
    coverUrl: book.cover,
    availability: availabilityOf(book),
  };
}
```

### 4.3 Details

`getDetails` returns the item fields (section 4.2) and these optional
fields (`book_details.dart`).

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `description` | string | No | At most 10000 code points (`descriptionMaxLength`) | Dropped |
| `publisher` | string | No | At most 200 code points (`publisherMaxLength`) | Dropped |
| `releaseDate` | string | No | `YYYY`, `YYYY-MM` or `YYYY-MM-DD` | Dropped. The year range is Not specified |
| `language` | string | No | A canonical BCP 47 tag, at most 35 characters (`languageMaxLength`) | Dropped |
| `series` | object `{ name, position? }` | No | `name`: display text of at most 200 code points (`seriesNameMaxLength`), required. `position`: number from 0 to 100000 (`maxSeriesPosition`), optional | Dropped when `name` is missing or the object is invalid |
| `chapters` | list of `{ title, durationSeconds? }` | No | At most 1000 chapters (`maxChapters`). `title`: display text of at most 300 code points (`chapterTitleMaxLength`), required. `durationSeconds`: integer 0 to 31536000 | A list with more than 1000 entries is dropped. One bad chapter drops the whole list |
| `sampleUrl` | string (URL) | No | At most 2048 characters (`urlMaxLength`). `https`, printable ASCII only (no space, backslash or control character), no user info, default port, a host that matches a `permissions.network` entry. The fragment is removed | Dropped (alone) |
| `sizeBytes` | integer | No | An exact integer from 0 to 9007199254740991. `412000000` and `412000000.0` are accepted; `-5`, `1.5` and a string are not | Dropped (alone) |
| `acquireMethods` | list of strings | No | Values `free` and `credit` are kept. At most 16 entries are read (`maxAcquireMethods`) | Unknown values are ignored |

`sampleUrl` is the address of an audio sample of the title. It is held
to the same address rule as a download file: a host outside your
`permissions.network` (for example `https://evil.example/sample.mp3`
when you list only `cdn.example.org`) drops it, even though a cover
address on that host would pass (section 4.2). `sizeBytes` is the total
size of the download in bytes. `null` counts as absent and is not an
issue.

An invalid `sampleUrl` or `sizeBytes` never costs more than that field.
The host drops it, keeps every other field of the details, and does not
fault the plugin, so it does not count toward suspension. It writes one
warning entry to the plugin's log for the whole result: `getDetails
result: N item(s) or field(s) dropped or cut`, with the reason counts
and the paths of the first five issues (for example `sampleUrl` and
`sizeBytes`). The entry holds paths and reasons, never the dropped value.
A valid value is passed through unchanged (the address keeps its
normalised host).

`getDetails` is rejected as a whole when the result is not an object,
when a required item field is invalid, or when its `id` differs from
the requested id (`id-mismatch`).

### 4.4 Metadata candidates

`lookupMetadata` returns a list. Each candidate has the item fields
(section 4.2), the details fields (section 4.3), and these fields.

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `id` | string | Yes | Opaque, 1 to 256 characters | Candidate dropped |
| `confidence` | number | Yes | 0 to 1 | Candidate dropped |

The host keeps the first 10 valid candidates in plugin order
(`maxMetadataCandidates`). It then sorts them by `confidence`, highest
first. A repeated `id` drops the later candidate. A result that is not
a list is rejected as a whole.

### 4.5 Account summary

`getAccount` returns this object (`account_summary.dart`). `signIn`
also accepts it.

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `signedIn` | boolean | Yes | | A missing or non-boolean value rejects the whole result |
| `displayName` | string | No | Display text, at most 200 code points | Dropped |
| `creditBalance` | integer | No | 0 or more | Dropped |
| `ownedCount` | integer | No | 0 or more | Dropped |

A summary with `signedIn: false` ignores the other fields.

The host compares every `creditBalance` with the credits the user
confirmed ("Balance monitoring around `getAccount` and `acquire`",
section 2). A drop it cannot explain suspends the plugin.

### 4.6 Progress entries

`pullProgress` returns a list of entries. `pushProgress` returns
`{ accepted }`
(`progress_entry.dart`).

Entry fields:

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `bookId` | string | Yes | Opaque id | Entry dropped |
| `positionSeconds` | number | Yes | Finite, 0 to 31536000 | Entry dropped |
| `finished` | boolean | Yes | | Entry dropped |
| `updatedAt` | string | Yes | RFC 3339 with `Z` or an offset, at most 40 characters | Entry dropped |

An `updatedAt` more than one day ahead of the host clock
(`maxClockSkew`) drops the entry. A repeated `bookId` drops the later
entry. At most 1000 entries are kept (`maxProgressEntries`). A result
that is not a list is rejected as a whole.

The push result `{ accepted }` needs an integer `accepted` from 0 up to
the number of entries pushed. A result that claims more is rejected as
a whole, with `plugin-fault` reason `invalid-output`.

### 4.7 Acquire result

`acquire` returns `{ status }` (`acquire_result.dart`).

| Field | Type | Required | Allowed values | Invalid value |
| --- | --- | --- | --- | --- |
| `status` | string | Yes | `owned`, `pending` | The whole result is rejected (`plugin-fault`, `invalid-output`) |

Other fields are ignored. A plugin cannot report a cost or a balance
here. The balance is read with `getAccount`.

### 4.8 Download descriptor

`getDownload` returns `{ files, chapters?, contentKey?, expiresAt? }`
(`download_descriptor.dart`). The descriptor is all or nothing. A
problem rejects the whole descriptor with `plugin-fault` reason
`invalid-descriptor`. The exception is `chapters`, which is dropped
alone.

Descriptor fields:

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `files` | list of file objects | Yes | 1 to 1000 entries (`maxDownloadFiles`) | Missing, empty, non-list or over 1000: descriptor rejected |
| `chapters` | list of `{ title, durationSeconds? }` | No | As in section 4.3 | Dropped |
| `contentKey` | object | No | See below | See below |
| `expiresAt` | string | No | RFC 3339 | Rejected when the type is wrong or the date is invalid. A date in the past is accepted |

Each file object:

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `url` | string (URL) | Yes | HTTPS, on the plugin's `permissions.network` allowlist | Descriptor rejected (`url-not-allowed`) |
| `sizeBytes` | integer | Yes | 1 to 68719476736 (`maxDownloadBytes`). With a content key, the minimum is 1 plus the cipher tag: 17 for `aes-256-gcm` | Descriptor rejected |
| `mimeType` | string | Yes | `type/subtype`, lower-cased, at most 255 characters (`mimeTypeMaxLength`) | Descriptor rejected |
| `sha256` | string | No | Exactly 64 hex digits, lower-cased | Descriptor rejected |
| `headers` | object of strings | No | At most 16 headers (`maxDownloadHeaders`). Names are tokens of at most 64 characters, values are visible ASCII of at most 4096 characters. Names must be unique ignoring case | Descriptor rejected. The host-owned names in section 5 and every `proxy-*` name are refused (`forbidden-header`) |
| `iv` | string | No | Base64 of the cipher's IV length. Allowed only in the cases below | Descriptor rejected (`unexpected-field`) |

No two files may share a URL. The sizes of all files together must
stay within the maximum.

`contentKey`:

| Field | Type | Required | Rule |
| --- | --- | --- | --- |
| `scheme` | string | Yes | Exactly one of the three values below. Case-sensitive |
| `key` | string | Yes | Standard base64 (RFC 4648, with `+`, `/` and `=` padding), canonical, of exactly the key length |
| `iv` | string | Depends on `perFile` | Standard base64 of exactly the IV length |
| `perFile` | boolean | No | When `true`, every file carries its own `iv`, and `contentKey.iv` must be absent. Otherwise `contentKey.iv` is required and no file may carry one |

Supported schemes (`ContentKeyScheme`):

| `scheme` | Key length | IV length | Tag |
| --- | --- | --- | --- |
| `aes-128-ctr` | 16 bytes | 16 bytes | none |
| `aes-256-ctr` | 32 bytes | 16 bytes | none |
| `aes-256-gcm` | 32 bytes | 12 bytes | 16 bytes |

A missing or non-string `scheme`, any other scheme, or a content key
that holds a value that is not JSON data (such as a function), gives
`plugin-fault` reason `unsupported-cipher`. Any other problem with the
key gives `invalid-descriptor`.

The host decrypts with its own implementation. The key and IVs are
registered as secrets, so they never appear in the log.

`expiresAt` is a time when the descriptor needs a refresh. If it is
within 60 seconds of the transfer start, the host calls `getDownload`
again first (`descriptorRefreshMargin`).

### 4.9 Text search page and text items

`searchTexts` returns `{ items, nextPage? }`. Its rules match section
4.1, except that at most 100 items are kept (`maxTextSearchItems`).

Text item (`text_item.dart`):

| Field | Type | Required | Bounds | Invalid value |
| --- | --- | --- | --- | --- |
| `id` | string | Yes | Opaque | Item dropped |
| `title` | string | Yes | As section 4.2 | Item dropped |
| `authors` | list of strings | Yes | As section 4.2 | Item dropped |
| `language` | string | No | Canonical BCP 47 tag, as section 4.3 | Dropped, item kept |
| `formats` | list of format objects | Yes | See below | Item dropped when the list is missing, not a list, or has no valid entry |

A text item must not carry `availability` or `price`. Any non-null
value of either key drops the item with `unsupported-availability`.
Text items have no price or credit cost.

Format object:

| Field | Type | Required | Rule | Invalid value |
| --- | --- | --- | --- | --- |
| `format` | string | Yes | Exactly `epub`, `mobi` or `txt` (lower case) | Entry removed. The item is kept if another entry is valid |
| `sizeBytes` | integer | No | Non-negative integer | Ignored (size unknown). The entry is kept |
| `label` | string | No | Display text, at most 100 characters (`textFormatLabelMaxLength`) | Dropped, entry kept |

An entry that repeats an earlier `format` is removed. The host looks at
at most 16 entries (`maxTextFormatEntries`). Unknown fields of an item
or an entry are ignored.

A result with more array elements in total than the bridge limit
(`maxPluginValueItems`, 5000) is not truncated. It fails with
`plugin-fault` reason `output-limit` at the bridge, before validation,
and nothing reaches the caller. Within the limit, items beyond the 100
kept are cut with one `too-many` issue in the log, and the result is
not a fault.

### 4.10 Text download descriptor

`getTextDownload` returns `{ file, format, expiresAt? }`
(`text_download_descriptor.dart`). Like an audio descriptor, every
problem rejects the whole descriptor with `plugin-fault` reason
`invalid-descriptor`.

| Field | Type | Required | Rule |
| --- | --- | --- | --- |
| `file` | object | Yes | Exactly one file object |
| `format` | string | Yes | Exactly `epub`, `mobi` or `txt`. Must equal the requested format (`format-mismatch` otherwise) |
| `expiresAt` | string | No | RFC 3339. A past date is accepted |

The `file` object:

| Field | Type | Required | Rule |
| --- | --- | --- | --- |
| `url` | string (URL) | Yes | HTTPS, on the plugin's allowlist |
| `sizeBytes` | integer | No | When given, from 1 to 104857600 (`maxTextDownloadBytes`, 100 MiB) |
| `sha256` | string | No | 64 hex digits, as section 4.8 |
| `headers` | object | No | As section 4.8, including `forbidden-header` |

A top-level `contentKey` at any non-null value (even `{}` or `false`)
rejects the descriptor with `content-key-not-allowed`; a null one counts
as absent. Other unknown top-level and `file` fields are ignored and do
not reach the caller. A `files` key with a
non-null value is refused (`too-many`, or `unexpected-field`).

### 4.11 Contract reason codes

These are the reasons the host logs for dropped items, fields and
rejections (`contract_result.dart`). The plugin never sees them.

Rejection and issue reasons:

`not-an-object`, `not-a-list`, `missing-field`, `wrong-type`, `empty`,
`too-long`, `out-of-range`, `invalid-id`, `duplicate-id`,
`id-mismatch`, `invalid-url`, `url-not-allowed`, `unknown-value`,
`unsupported-availability`, `invalid-date`, `invalid-language`,
`future-timestamp`, `too-many`, `truncated`, `invalid-encoding`,
`forbidden-header`, `unexpected-field`, `content-key-not-allowed`,
`format-mismatch`, `needs-newer-api`, `reserved-tag`, `price-tag`,
`duplicate-tag`.

Issue kinds: `item-dropped`, `field-dropped`, `truncated`.

## 5. Errors

### 5.1 How a plugin reports an error

```js
throw new host.PluginError(code, message, options);
```

- `code`: a string. Use one of the five codes in 5.2.
- `message`: optional string. The host shows it as plain text, cut to
  200 characters (`maxPluginErrorMessageChars`). Control characters
  and bidi controls become spaces. The message is never shown as markup.
- The host redacts the plugin's registered secrets (secure-storage
  values, cookies, sign-in callback values, download header values and
  keys) and credentials its log rules recognise (such as
  `Authorization` values and `token=` parameters) in every error text
  before it shows, reports or records it: the `PluginError` message,
  and the name and message of any other thrown value. It redacts
  before it cuts the message, so no part of a secret is left at the
  cut. Each one becomes `[redacted]`. Do not put secrets in errors.
- `options`: optional object.
  - `reason`: optional string, from the vocabulary in 5.3.
  - `retryAfterSeconds`: optional number. The host honours it only for
    `rate-limited`. It is rounded up to whole seconds and limited to
    3600 (`maxPluginRetryAfterSeconds`). Negative or non-finite values
    are dropped.
  - `preparing`: added in API 1.2, see below.

#### Added in API 1.2: the `preparing` option

A plugin that declares `apiVersion` `1.2` or later may say how far a
still-preparing download is, on a `getDownload` answer of code
`rate-limited` that has a `retryAfterSeconds` (the "Preparing
download" wait):

```js
throw host.PluginError('rate-limited', 'Preparing at TorBox', {
  retryAfterSeconds: 30,
  preparing: { provider: 'TorBox', progress: 0.42, stage: 'fetching' },
});
```

Every member is optional and untrusted. The host keeps each one only
when it passes its rule and drops it otherwise, with no error, no fault
and no suspension strike (`keepPreparingDetail` in
`lib/src/gateway/preparing_detail_rules.dart`):

- `provider`: trimmed, then kept only when it is at most 40 UTF-16
  units (`maxPreparingProviderChars`), one line with no control, bidi
  or zero-width character, unchanged by secret redaction, and equal,
  character for character, to the `label` of an option of one of the
  plugin's own `enum` settings in its manifest.
- `progress`: kept only when a finite number from 0 to 1.
- `stage`: kept only when `queued`, `fetching` or `finalising`.

Unknown members are ignored. The detail is ignored on every other
code and entry point (`getTextDownload` included), without
`retryAfterSeconds`, and from a plugin that declares 1.0 or 1.1. What
the host keeps only fills its own fixed sentences ("Sent to TorBox.
Preparing: 42%"); it never reaches a notification or a log.

A thrown value that is not a `PluginError` is reported as
`plugin-fault` with reason `exception`. So is a `PluginError` with an
unknown code, and a `PluginError` with code `plugin-fault`.

### 5.2 Codes a plugin may use

| Code | Host behaviour |
| --- | --- |
| `auth-required` | The account is shown as needing sign-in. Not a fault |
| `not-entitled` | The user does not own the title, or it is gone. Not a fault |
| `rate-limited` | The host waits before calling the same entry point of this plugin again (default 60 seconds, at most 3600), answering `rate-limited` reason `back-off` meanwhile. Other entry points and plugins are not affected. A success lifts it. Nothing else is spaced. Not a fault |
| `network` | The plugin could not reach its service. Not a fault |
| `plugin-fault` | The plugin broke the contract or the sandbox limits. It counts toward suspension |

The host shows each failure as plain text, attributed to the plugin by
name, for example `Shelf: Try again in a minute`. Text the plugin wrote
follows as `Shelf said: "..."`, with control characters removed, secrets
redacted and at most 200 characters. It is never read as markup. The
table is `describeGatewayError` (`error_mapping.dart`).

### 5.3 Reasons a plugin may use

Only these reasons are kept on an error that the plugin made. Any other
reason is dropped.

| Code | Reasons kept |
| --- | --- |
| `auth-required` | `cancelled` |
| `not-entitled` | `not-found` |
| `rate-limited` | None |
| `network` | None |

Reasons on a `plugin-fault` are kept only when the host made them.

### 5.4 Reasons the host produces

These reach the plugin as errors when a host call fails. A plugin can
see them in `code` and `reason`, and can rethrow them.

**`network`**

| Reason | Meaning |
| --- | --- |
| `offline` | The device has no connection (no DNS lookup or connection is made) |
| `insecure-scheme` | The URL is not HTTPS |
| `domain-not-allowed` | The URL or a redirect is not on the allowlist |
| `address-not-allowed` | The host name resolved to an address that is not allowed |
| `response-too-large` | The body or the response head is over its limit |
| `too-many-redirects` | More than 5 redirects |
| `dns-failed` | The host name could not be resolved |
| `connect-failed` | No vetted address accepted a connection |
| `tls-failed` | The TLS handshake or certificate check failed |
| `timeout` | A phase or the 20 second deadline expired |
| `protocol-error` | The server sent an invalid response |
| `aborted` | The request was cancelled |
| `invalid-json` | A `responseType: "json"` body is not valid JSON |

**`plugin-fault`**

| Reason | Meaning |
| --- | --- |
| `invalid-request` | A `host.fetch` argument or header is not valid |
| `invalid-argument` | A `host.storage`, `host.secureStorage` or `host.settings` argument is not valid |
| `storage-quota` | A storage quota or entry limit would be exceeded |
| `host-error` | A host store failed. The message is generic |
| `secure-storage-unavailable` | No secure store on this device |
| `host-call-limit` | The call has more than 64 host requests in flight (`maxHostCallsInFlight`) |
| `invalid-descriptor` | A download or text descriptor was refused |
| `unsupported-cipher` | A content key uses a scheme the host does not support |
| `invalid-output` | An entry point result was refused |
| `invalid-method` | `acquire` was called with a method other than the confirmed one (the plugin is not called) |
| `sign-in-domain-not-allowed` | `host.auth.openSignIn` was given a URL that is not `https` on a `permissions.signIn` host (no sheet opens) |
| `exception` | A thrown value that is not a valid `PluginError` |
| `cpu-limit` | The call used more than 2 seconds of CPU |
| `timeout` | The call exceeded its wall-clock deadline |
| `memory-limit` | The heap limit (64 MiB) was reached |
| `output-limit` | A value crossing the bridge is over a limit on its size, depth or array items |
| `missing-entry-point` | The bundle does not export a declared entry point |
| `runtime-error` | The plugin runtime failed |

**`rate-limited`**

| Reason | Meaning |
| --- | --- |
| `secure-storage-locked` | The keychain is locked. Retry after 60 seconds |
| `queue-full` | With one call running, 4 more may wait (`pluginMaxQueuedCalls`). A further call fails. The retry hint is 1 second (`pluginQueueRetryAfterSeconds`) |
| `queue-wait` | A call waited in the queue longer than 60 seconds (`pluginQueueWaitLimit`) |
| `back-off` | The host has not called this entry point again yet, after an earlier `rate-limited` answer |
| `sign-in-busy` | Another sign-in sheet is open. Retry after 1 second |

**`auth-required`**

| Reason | Meaning |
| --- | --- |
| `cancelled` | The user closed the sign-in sheet, or the call ended while it was open |
| `sign-in-unavailable` | No sign-in sheet could be shown |
| `sign-in-during-acquire` | `host.auth.openSignIn` was called while `acquire` ran (no sheet opens) |

**`not-entitled`**: the reason `not-found` can come from the plugin, as
in the fixture.

Other reasons the host uses inside the app, such as `not-installed`,
`disabled`, `suspended`, `damaged`, `unavailable` and
`confirmation-refused`, are never shown to a plugin. Plugin code does
not see them.

## 6. Limits

Each value is copied from the file named in the table. The constant
name is the name in code. `ContractLimits.x` is a constant of the class
`ContractLimits` in `packages/golpo_core/lib/src/plugins/contracts/contract_limits.dart`.

The package size limits (package, icon, signature and archive sizes)
belong to the package spec and are not part of the API. They are left out.

### 6.1 Sandbox and calls

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Value crossing the bridge, JSON text | 2 | MiB (2 * 1024 * 1024 bytes) | `maxPluginValueBytes` (`policy.dart`) |
| Nesting depth of such a value | 32 | levels | `maxPluginValueDepth` (`policy.dart`) |
| Array items in such a value, whole value | 5000 | items | `maxPluginValueItems` (`policy.dart`) |
| Heap of one plugin runtime | 64 | MiB | `pluginHeapLimitBytes` (`policy.dart`) |
| JavaScript stack | 512 | KiB | `pluginStackLimitBytes` (`policy.dart`) |
| CPU per call, and top-level code at load | 2 | seconds | `pluginCpuBudget` (`policy.dart`) |
| Wall-clock deadline per call | 30 | seconds | `pluginCallDeadline` (`policy.dart`) |
| Wall-clock deadline of `signIn`, `acquire`, `getDownload` | 120 | seconds | `pluginCallDeadlines` (`policy.dart`) |
| Load deadline | 10 | seconds | `pluginLoadDeadline` (`policy.dart`) |
| Calls queued behind one running call | 4 | calls | `pluginMaxQueuedCalls` (`policy.dart`) |
| Longest wait in the queue | 60 | seconds | `pluginQueueWaitLimit` (`policy.dart`) |
| Host requests in flight per call | 64 | requests | `maxHostCallsInFlight` (`policy.dart`) |
| Loaded runtimes at once | 6 | runtimes | `pluginMaxLoadedRuntimes` (`policy.dart`) |
| Wait for a place, when all are busy, before the longest running call is stopped | 3 | seconds | `pluginPlacePatience` (`policy.dart`) |
| Idle time before unload | 5 | minutes | `pluginIdleUnloadAfter` (`policy.dart`) |
| Faults that suspend a plugin | 5 | faults | `pluginFaultSuspendThreshold` (`policy.dart`) |
| Window the faults are counted in | 10 | minutes | `pluginFaultWindow` (`policy.dart`) |

### 6.2 `host.fetch`

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Response body | 10 | MB (spec); effective 2 MiB, see the gap below | `fetchMaxResponseBytes` (`policy.dart`) |
| Overall deadline per request | 20 | seconds | `fetchDeadline` (`policy.dart`) |
| Requests in flight per plugin | 6 | requests | `fetchMaxConcurrent` (`policy.dart`) |
| Redirects followed | 5 | redirects | `fetchMaxRedirects` (`policy.dart`) |
| User-Agent length | 256 | printable ASCII characters | `fetchMaxUserAgentChars` (`policy.dart`) |
| URL length | 8192 | UTF-16 units (8 * 1024) | `fetchMaxUrlLength` (`policy.dart`) |
| Request headers, count | 64 | headers | `fetchMaxRequestHeaders` (`policy.dart`) |
| Request headers, total | 32 | KiB (32 * 1024 bytes) | `fetchMaxRequestHeaderBytes` (`policy.dart`) |
| Response head, total | 64 | KiB (64 * 1024 bytes) | `fetchMaxResponseHeaderBytes` (`policy.dart`) |
| gzip member header of a response body | 16 | KiB (16 * 1024 bytes) | `fetchMaxGzipHeaderBytes` (`policy.dart`) |
| Addresses tried per DNS answer | 16 | addresses | `fetchMaxResolvedAddresses` (`policy.dart`) |
| DNS lookup per hop | 10 | seconds | `fetchDnsTimeout` (`policy.dart`) |
| TCP connect and TLS handshake per hop | 10 | seconds | `fetchConnectTimeout` (`policy.dart`) |
| Response head wait | 10 | seconds | `fetchResponseHeadTimeout` (`policy.dart`) |
| Gap between body chunks | 10 | seconds | `fetchIdleTimeout` (`policy.dart`) |

**Known gap.** The spec caps a `host.fetch` response at 10 MB. The
fetch service passes the bridge limit (`maxPluginValueBytes`, 2 MiB)
as its default `resultLimitBytes`, so the effective cap is 2 MiB. A
larger body is refused with `network` reason `response-too-large`. The
transport for larger bodies does not exist yet. The code comment in
`plugin_fetch_service.dart` says so.

### 6.3 Storage and secure storage

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| `host.storage` total | 1 | MiB | `pluginStorageQuotaBytes` (`policy.dart`) |
| `host.storage` per-entry overhead | 64 | bytes | `storageEntryOverheadBytes` (`policy.dart`) |
| `host.storage` key length | 256 | UTF-16 units | `maxStorageKeyChars` (`policy.dart`) |
| `host.storage` entries per plugin | 1000 | entries | `maxStorageEntries` (`policy.dart`) |
| `host.secureStorage` entries | 32 | entries | `maxSecureStorageEntries` (`policy.dart`) |
| `host.secureStorage` value | 8 | KiB (8192 bytes of UTF-8) | `maxSecureStorageValueBytes` (`policy.dart`) |
| `host.secureStorage` key length | 64 | characters | `maxSecureStorageKeyChars` (`policy.dart`) |
| `host.secureStorage` locked retry hint | 60 | seconds | `secureStorageLockedRetryAfterSeconds` (`policy.dart`) |

### 6.4 Logs and errors

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Log message | 2000 | UTF-16 units | `maxLogMessageChars` (`policy.dart`) |
| Log `fields` JSON | 4000 | UTF-16 units | `maxLogFieldsChars` (`policy.dart`) |
| Log entries per call | 200 | entries | `maxLogEntriesPerCall` (`policy.dart`) |
| Log entries kept per plugin | 1000 | entries | `maxLogEntriesPerPlugin` (`policy.dart`) |
| Log bytes kept per plugin | 512 | KiB | `maxLogBytesPerPlugin` (`policy.dart`) |
| `PluginError` message | 200 | UTF-16 units | `maxPluginErrorMessageChars` (`policy.dart`) |
| `retryAfterSeconds` honoured | 3600 | seconds | `maxPluginRetryAfterSeconds` (`policy.dart`) |
| `preparing.provider` kept | 40 | UTF-16 units | `maxPreparingProviderChars` (`policy.dart`) |
| Spend confirmation lifetime | 60 | seconds | `spendConfirmationLifetime` (`policy.dart`) |

### 6.5 Gateway arguments

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Search text, author, narrator | 256 | characters | `maxGatewayQueryChars` (`policy.dart`) |
| Metadata title | 300 | characters | `maxGatewayMetadataTitleChars` (`policy.dart`) |
| Metadata author name | 200 | characters | `maxGatewayMetadataPersonChars` (`policy.dart`) |
| Progress entries pushed | 1000 | entries | `ContractLimits.maxProgressEntries` (`contract_limits.dart`) |
| Back-off after `rate-limited` with no retry hint (every entry point) | 60 | seconds | `gatewayDefaultBackoff` (`policy.dart`) |
| Plugin name shown in a user message | 60 | characters | `maxAttributedNameChars` (`policy.dart`) |
| Descriptor refresh calls for one text download | 3 | calls | `maxTextDescriptorRefreshAttempts` (`policy.dart`) |
| Position and duration | 31536000 | seconds | `ContractLimits.maxDurationSeconds` (`contract_limits.dart`) |

### 6.6 Returned data

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Search items kept | 100 | items | `ContractLimits.maxSearchItems` |
| Metadata candidates kept | 10 | candidates | `ContractLimits.maxMetadataCandidates` |
| Chapters | 1000 | chapters | `ContractLimits.maxChapters` |
| Names per item | 20 | names | `ContractLimits.maxPeople` |
| Acquire methods read | 16 | entries | `ContractLimits.maxAcquireMethods` |
| Id length | 256 | characters | `ContractLimits.idMaxLength` |
| Page token length | 512 | characters | `ContractLimits.pageTokenMaxLength` |
| Title | 300 | code points | `ContractLimits.titleMaxLength` |
| Person name | 200 | code points | `ContractLimits.personNameMaxLength` |
| Description | 10000 | code points | `ContractLimits.descriptionMaxLength` |
| Publisher | 200 | code points | `ContractLimits.publisherMaxLength` |
| Series name | 200 | code points | `ContractLimits.seriesNameMaxLength` |
| Chapter title | 300 | code points | `ContractLimits.chapterTitleMaxLength` |
| Display name | 200 | code points | `ContractLimits.displayNameMaxLength` |
| Language tag | 35 | characters | `ContractLimits.languageMaxLength` |
| URL | 2048 | characters | `ContractLimits.urlMaxLength` |
| Series position | 0 to 100000 | number | `ContractLimits.maxSeriesPosition` |
| Credits in an availability | 1 to 1000 | credits | `ContractLimits.maxCredits` |
| Earliest and latest year of a timestamp | 1000 to 2999 | year | `ContractLimits.minYear`, `ContractLimits.maxYear` |
| Clock skew allowed for `updatedAt` | 1 | day | `ContractLimits.maxClockSkew` |
| Download files | 1000 | files | `ContractLimits.maxDownloadFiles` |
| Download bytes, one file or all together | 68719476736 | bytes (64 GiB) | `ContractLimits.maxDownloadBytes` |
| Download headers | 16 | headers | `ContractLimits.maxDownloadHeaders` |
| Download header name | 64 | characters | `ContractLimits.downloadHeaderNameMaxLength` |
| Download header value | 4096 | characters | `ContractLimits.downloadHeaderValueMaxLength` |
| MIME type | 255 | characters | `ContractLimits.mimeTypeMaxLength` |
| Descriptor refresh margin | 60 | seconds | `ContractLimits.descriptorRefreshMargin` |
| Text search items kept | 100 | items | `ContractLimits.maxTextSearchItems` |
| Text format entries read | 16 | entries | `ContractLimits.maxTextFormatEntries` |
| Text format label | 100 | characters | `ContractLimits.textFormatLabelMaxLength` |
| Text download size | 104857600 | bytes (100 MiB) | `ContractLimits.maxTextDownloadBytes` |
| Issues reported per result | 100 | issues | `ContractLimits.maxReportedIssues` |
| Largest exact integer | 9007199254740991 | 2^53 - 1 | `ContractLimits.maxSafeInteger` |

Spec and code disagree on the text size unit. The spec says 100 MB. The
code uses 100 MiB, and its comment says the spec does not say which
megabyte it means.

### 6.7 Sign-in

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Sign-in start URL | 4096 | characters | `signInMaxUrlChars` (`policy.dart`) |
| Callback URL returned | 8192 | characters | `signInMaxCallbackUrlChars` (`policy.dart`) |
| Cookie names per call | 16 | names | `signInMaxCookieNames` (`policy.dart`) |
| Cookie name | 256 | characters | `signInMaxCookieNameChars` (`policy.dart`) |
| Cookies returned | 64 | cookies | `signInMaxCapturedCookies` (`policy.dart`) |
| Cookie name and value | 4096 | UTF-8 bytes | `cookieMaxNameValueBytes` (`policy.dart`) |
| Time a call may wait for the user | 15 | minutes | `pluginUserWaitCap` (`policy.dart`) |
| Sheets open at once | 1 | sheet | (one sheet per app) |

### 6.8 Credits and confirmation

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Credits in a confirmable cost | 1 to 1000 | credits | `ContractLimits.maxCredits` |
| Confirmation token | 16 | random bytes (22 base64url characters) | `spendConfirmationTokenBytes` (`policy.dart`) |
| Life of a confirmation after the user's tap | 60 | seconds | `spendConfirmationLifetime` (`policy.dart`) |
| Time a late bill may still be explained | 1 | hour | `creditLateBillingWindow` (`policy.dart`) |
| Credit alerts kept per plugin | 20 | alerts | `maxCreditAlertsPerPlugin` (`policy.dart`) |
| Shortest time between two account refreshes the app asks for | 1 | minute | `accountMinRefreshInterval` (`policy.dart`) |

### 6.9 `host.crypto`

| Limit | Value | Unit | Constant (file) |
| --- | --- | --- | --- |
| Bytes per `host.crypto.randomBytes` call | 1 to 1024 | bytes | `maxCryptoRandomBytes` (`policy.dart`) |
| Input of one `host.crypto.sha256` call | 64 | KiB (64 * 1024 bytes) | `maxCryptoHashInputBytes` (`policy.dart`) |

## 7. Manifest permissions that affect the API

The full manifest rules are in the package spec,
`openspec/changes/add-plugin-runtime/specs/plugin-package/spec.md`.
This section lists only the rules that change what the API gives a
plugin.

### 7.1 `permissions.network`

A list of host names. Each entry is an exact host or a single-level
wildcard such as `*.example.org`. A wildcard covers exactly one more
label. The host refuses a `*` anywhere else, a wildcard on a public
suffix, duplicates, and more than 64 entries (`DomainAllowlist.maxPatterns`).

#### Added in API 1.3: `"*"`, any public website

The entry `"*"`, alone or beside named hosts, allows every public host
name. A manifest that declares it with an `apiVersion` below `1.3` is
refused with `manifest.invalid-permission`. It covers `host.fetch`,
every redirect hop, descriptor files, covers and samples, and nothing
else changes: HTTPS, port 443, no user info, no IP address in any
spelling, no single-label, local or special-use name (nor `.test`), the
address check on every hop, 5 redirects at most, and credential headers
dropped on a redirect to another host. A name under `.test`, and the
development hosts of a development build, need an entry that names
them. `permissions.signIn` never accepts `"*"`. The host downloads the
sample of such a plugin itself, under these rules, before it plays it.
The user reads "Can contact any website" before installing.

An empty list means no network access. Then `host.fetch` is not
granted (section 3.1). Descriptor and sample URLs are checked against
this list.

### 7.2 `permissions.signIn`

The list of hosts where the user may type the store's password.
`host.auth.openSignIn` opens only these hosts and captures cookies only
from them (section 3.6). The rules are checked when a package is
installed (`sign_in_domains.dart`):

- With the `account` capability the key is required and the list must
  not be empty. Without `account` the key must be absent, even as an
  empty list. Otherwise the package is refused with
  `manifest.inconsistent-permissions` for `permissions.signIn`. A JSON
  `null` counts as absent.
- Each entry is one exact host name. A `*` anywhere is refused, so no
  wildcard. An entry has no scheme, port, path, query, fragment, user
  info, escape or white space, is not an IP address in any spelling, is
  not a single label, a local or special-use name or a public suffix.
  A bad entry is refused with `manifest.invalid-permission` for
  `permissions.signIn[i]`.
- Each entry must be matched by a `permissions.network` entry, as that
  list matches: an exact entry, or a single-level wildcard such as
  `*.example.com`, which covers `login.example.com` but neither
  `example.com` nor `a.login.example.com`.
- Entries are normalised: lower case, one trailing dot removed,
  Unicode labels turned into A-labels. The normalised form is what the
  host records and enforces. Two entries equal after that are refused as
  duplicates. At most 64 entries are allowed
  (`DomainAllowlist.maxPatterns`).
- The install consent screen lists these hosts.

At run time `openSignIn` compares the host of your `url` with this list
exactly: `https`, port 443, no user info, the host decoded once and
normalised. `https://sub.login.example.org/` is not
`login.example.org`.

### 7.3 `permissions.secureStorage`

A boolean. `true` grants `host.secureStorage` (section 3.7). `false` or
absent leaves the member out of `host`.

### 7.4 Settings declarations

`settings` is a list of declarations. The host reads them in
`packages/golpo_core/lib/src/plugins/plugin_manifest.dart`. Each one has:

| Field | Type | Meaning |
| --- | --- | --- |
| `key` | string | The name used by `host.settings.get` |
| `label` | string | Text shown to the user |
| `type` | string | `string`, `boolean`, `integer` or `enum`; since API 1.1 also `secret` (default `""`, at most 1024 characters) |
| `default` | value | The value used when the user has not set one |
| `options` | list of `{ value, label }` | Required for `enum` only |

`password` is not a valid type.

Section 3.8 describes how the host uses a declared setting.

## Versioning of this document

This document describes API 1.0, with the 1.1 additions marked. A later minor version adds optional
members only. A later major version may change or remove anything here.
