---
title: Entry points reference
targets: "1.4"
---

# Entry points reference

> This page is generated from `packages/plugin_sdk/types/entry-points.d.ts` by `npm run docs:gen:entry-points`. Do not edit it by hand: change the source and run the command again.

An entry point is an exported async function that the host calls. This page lists every entry point of host API 1.4: the capability that requires it, its arguments and result, the errors it should throw, its deadline and its limits. It then lists the data shapes the arguments and results use, field by field.

You export an entry point from `definePlugin`. The types require every entry point of a capability you declare, and refuse an entry point of a capability you did not declare. The signatures below are the declarations you compile against. The limits come from `policy/limits.json`.

## Entry points

| Entry point | Capability | Summary |
| --- | --- | --- |
| [`search`](#search) | `search` | One page of results. |
| [`getDetails`](#getdetails) | `search` | The details of one title. |
| [`getDownload`](#getdownload) | `source` | The download descriptor the host checks before any transfer. |
| [`signIn`](#signin) | `account` | Runs the sign-in. |
| [`signOut`](#signout) | `account` | Ends the session. |
| [`getAccount`](#getaccount) | `account` | The account summary. |
| [`acquire`](#acquire) | `account` | Obtains the title for the cost the user confirmed. |
| [`lookupMetadata`](#lookupmetadata) | `metadata` | Candidate records for a title. |
| [`pushProgress`](#pushprogress) | `progress-sync` | Stores reading positions. |
| [`pullProgress`](#pullprogress) | `progress-sync` | The entries updated after `since`, or all of them when `since` is `null`. |
| [`searchTexts`](#searchtexts) | `texts` | One page of text results. |
| [`getTextDownload`](#gettextdownload) | `texts` | The descriptor of one format of a text. |

## Capabilities

A plugin declares capabilities in its manifest. A capability requires the entry points listed for it. The host calls only the entry points of the capabilities the plugin declares and the user has not disabled.

| Capability | Required entry points | Optional entry points |
| --- | --- | --- |
| `search` | [`search`](#search), [`getDetails`](#getdetails) | none |
| `source` | [`getDownload`](#getdownload) | none |
| `account` | [`signIn`](#signin), [`signOut`](#signout), [`getAccount`](#getaccount), [`acquire`](#acquire) | none |
| `metadata` | [`lookupMetadata`](#lookupmetadata) | none |
| `progress-sync` | [`pushProgress`](#pushprogress), [`pullProgress`](#pullprogress) | none |
| `texts` | [`searchTexts`](#searchtexts), [`getTextDownload`](#gettextdownload) | none |

Host API 1.4 adds no optional entry points beyond these.

## Errors

An entry point reports a failure with `throw host.PluginError(code, message)`. The codes are `auth-required`, `not-entitled`, `rate-limited`, `network`, `plugin-fault`. The sections below name the codes each entry point should give. See [`host.PluginError`](host-api.md#hostpluginerror) for the constructor, the reasons and the retry options. The [error code reference](errors.md#run-time-error-codes) says what the host does for each code.

## Entry point reference

### `search`

Required for the capability `search`.

One page of results. Returns a search page; at most 100 valid items are kept (`maxSearchItems`).

```ts illustrative
search(query: SearchQuery, page: PageToken): Promise<SearchPage>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `query` | [`SearchQuery`](#searchquery) | What to look for. |
| `page` | [`PageToken`](#pagetoken) | `null` for the first page, else the `nextPage` of the previous page. |

Result: [`SearchPage`](#searchpage).

Errors:

- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

Limits named above, from `policy/limits.json`:

- `maxSearchItems`: 100

### `getDetails`

Required for the capability `search`.

The details of one title. The `id` in the result must equal the requested `id`, or the whole result is rejected with `id-mismatch`.

```ts illustrative
getDetails(id: ItemId): Promise<BookDetails>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `id` | [`ItemId`](#itemid) | The id of an item of a search page. |

Result: [`BookDetails`](#bookdetails).

Errors:

- `not-entitled` with reason `not-found` when the store no longer lists the id.
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

### `getDownload`

Required for the capability `source`.

The download descriptor the host checks before any transfer. The host may itself fail the call with `plugin-fault` reasons `invalid-descriptor` or `unsupported-cipher`.

```ts illustrative
getDownload(id: ItemId): Promise<DownloadDescriptor>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `id` | [`ItemId`](#itemid) | The id of the title to download. |

Result: [`DownloadDescriptor`](#downloaddescriptor).

Errors:

- `not-entitled` when the user does not own the title.
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 120 seconds (`pluginCallDeadlinesMs`).

### `signIn`

Required for the capability `account`.

Runs the sign-in. The usual body calls `host.auth.openSignIn` with an authorization URL whose redirect address is `host.auth.callbackUrl`, exchanges the returned `code` with `host.fetch`, and keeps the tokens in `host.secureStorage`. Returns nothing or an account summary; the host then reads the account with `getAccount`. The deadline is paused while the sheet waits (at most `pluginUserWaitCapMs` per call).

```ts illustrative
signIn(): Promise<AccountSummary | void>
```

Arguments: none.

Result: `AccountSummary | void` ([`AccountSummary`](#accountsummary)).

Errors:

- `auth-required` (reason `cancelled` when the user closes the sheet).
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 120 seconds (`pluginCallDeadlinesMs`).

Limits named above, from `policy/limits.json`:

- `pluginUserWaitCapMs`: 900000 milliseconds

### `signOut`

Required for the capability `account`.

Ends the session. The result is ignored. The host wipes the plugin's secure storage afterwards, even when this fails or times out; `host.storage` and settings are kept.

```ts illustrative
signOut(): Promise<void>
```

Arguments: none.

Result: `void`.

Errors:

- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

### `getAccount`

Required for the capability `account`.

The account summary. The host calls it after a sign-in, on a refresh and before and after every `acquire`, and compares each reported `creditBalance` with what the user confirmed.

```ts illustrative
getAccount(): Promise<AccountSummary>
```

Arguments: none.

Result: [`AccountSummary`](#accountsummary).

Errors:

- `auth-required` when the session has expired.
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

### `acquire`

Required for the capability `account`.

Obtains the title for the cost the user confirmed. The host calls it only after the user confirms the title and the cost (the item's `availability` credits and the `credit` method of its details). Charge exactly that cost, once. `options.confirmationToken` is the idempotency key (see `AcquireOptions`). The host never cancels a running `acquire`. It opens no sign-in sheet during `acquire`. When the store asks for a new sign-in, throw `auth-required` before you charge: the app offers the sign-in, runs `signIn` and asks the user to confirm again.

```ts illustrative
acquire(id: ItemId, method: AcquireRequestMethod, options: AcquireOptions): Promise<AcquireResult>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `id` | [`ItemId`](#itemid) | The id of the title to obtain. |
| `method` | [`AcquireRequestMethod`](#acquirerequestmethod) | How to obtain it. |
| `options` | [`AcquireOptions`](#acquireoptions) | The confirmation token of the user's confirmation. |

Result: [`AcquireResult`](#acquireresult).

Errors:

- `auth-required` when the session has expired and nothing was charged.
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 120 seconds (`pluginCallDeadlinesMs`).

### `lookupMetadata`

Required for the capability `metadata`.

Candidate records for a title. At most 10 candidates are kept (`maxMetadataCandidates`; the rest are cut), sorted by `confidence`.

```ts illustrative
lookupMetadata(query: MetadataQuery): Promise<readonly MetadataCandidate[]>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `query` | [`MetadataQuery`](#metadataquery) | The title, authors and identifiers to match. |

Result: `readonly MetadataCandidate[]` ([`MetadataCandidate`](#metadatacandidate)).

Errors:

- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

Limits named above, from `policy/limits.json`:

- `maxMetadataCandidates`: 10

### `pushProgress`

Required for the capability `progress-sync`.

Stores reading positions. The host sends 1 to 1000 entries (`maxProgressEntries`; an empty list is never sent); the book ids are distinct within one call, and only books acquired through this plugin are sent. Returns how many were accepted.

```ts illustrative
pushProgress(entries: readonly ProgressEntry[]): Promise<PushProgressResult>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `entries` | `readonly ProgressEntry[]` ([`ProgressEntry`](#progressentry)) | The reading positions to store. |

Result: [`PushProgressResult`](#pushprogressresult).

Errors:

- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

Limits named above, from `policy/limits.json`:

- `maxProgressEntries`: 1000

### `pullProgress`

Required for the capability `progress-sync`.

The entries updated after `since`, or all of them when `since` is `null`.

```ts illustrative
pullProgress(since: string | null): Promise<readonly ProgressEntry[]>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `since` | `string \| null` | RFC 3339 UTC text (year 1000 to 2999), or `null` for all entries. |

Result: `readonly ProgressEntry[]` ([`ProgressEntry`](#progressentry)).

Errors:

- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

### `searchTexts`

Required for the capability `texts`.

One page of text results. At most 100 items are kept (`maxTextSearchItems`); `nextPage` is an opaque token of 1 to 512 characters. After a `rate-limited` answer the host does not call it again for `retryAfterSeconds` (60 seconds without a value), and it reports `network` reason `offline` itself when the device is offline. The plugin never writes files. A bad `query` or `page` never reaches the plugin: the host answers `invalid-argument`. The host keeps no paging state and does not stop a plugin that returns the same `nextPage` forever.

```ts illustrative
searchTexts(query: TextSearchQuery, page: PageToken): Promise<TextSearchPage>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `query` | [`TextSearchQuery`](#textsearchquery) | What to look for. |
| `page` | [`PageToken`](#pagetoken) | `null` for the first page, else the `nextPage` of the previous page. |

Result: [`TextSearchPage`](#textsearchpage).

Errors:

- `auth-required`, `not-entitled`, `rate-limited` or `network`.
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

Limits named above, from `policy/limits.json`:

- `maxTextSearchItems`: 100

### `getTextDownload`

Required for the capability `texts`.

The descriptor of one format of a text. Its `format` must equal the requested one. The descriptor has one `file` and no `contentKey`; the host enforces the allowlist, HTTPS and the 100 MiB size limit (`maxTextDownloadBytes`). It asks again, at most 3 times (`maxTextDescriptorRefreshAttempts`), when the descriptor is about to expire.

```ts illustrative
getTextDownload(id: ItemId, format: TextFormat): Promise<TextDownloadDescriptor>
```

Arguments:

| Name | Type | Description |
| --- | --- | --- |
| `id` | [`ItemId`](#itemid) | The id of the text. |
| `format` | [`TextFormat`](#textformat) | The format to download. A descriptor the host refuses (wrong `format`, a `contentKey`, a URL off the allowlist) fails the call with `plugin-fault` reason `invalid-descriptor`; the back-off and offline rules of `searchTexts` apply here too, kept apart. |

Result: [`TextDownloadDescriptor`](#textdownloaddescriptor).

Errors:

- `host.PluginError('not-entitled', message, { reason: 'not-found' })` when the text does not offer that format (the format-not-offered error).
- Any of the error codes of [`host.PluginError`](host-api.md#hostpluginerror) may be thrown. Any other thrown value is a fault with reason `exception`.

Deadline: 30 seconds (`pluginCallDeadlineMs`).

Limits named above, from `policy/limits.json`:

- `maxTextDownloadBytes`: 104857600 bytes
- `maxTextDescriptorRefreshAttempts`: 3

## Data shapes

The host checks every result. An invalid required field rejects the whole result; an invalid optional field is dropped and logged. A field marked optional may be left out, `undefined` or `null`. The types in `host.d.ts` that these shapes use (for example the error codes) are on the [host API page](host-api.md#types).

### `SearchQuery`

The query of `search`. Every string is at most 256 characters (`maxGatewayQueryChars`) and must be unchanged by display-text cleaning: no control, format or bidi characters, no line breaks, no leading or trailing spaces. The host sends only the keys the user filled in.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `text` | `string` | required | The words to search for: the title, or whatever the user typed. |  |
| `author` | `string` | optional | The author the user filled in. |  |
| `narrator` | `string` | optional | The narrator the user filled in. |  |

Limits named above, from `policy/limits.json`:

- `maxGatewayQueryChars`: 256 characters

### `PageToken`

The page token: `null` for the first page, else the `nextPage` of the previous page (an opaque string of 1 to 512 characters, `pageTokenMaxLength`).

```ts illustrative
type PageToken = string | null;
```

Limits named above, from `policy/limits.json`:

- `pageTokenMaxLength`: 512

### `TextSearchQuery`

The query of `searchTexts` (capability `texts`). `text` and `author` follow the rules of `SearchQuery` (at most 256 characters, no control characters); `language`, when the host sends it, is a canonical BCP 47 tag the plugin may use to restrict the results. A bad argument never reaches the plugin: the host answers `invalid-argument`.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `text` | `string` | required | The words to search for. |  |
| `author` | `string` | optional | The author the user filled in. |  |
| `language` | `string` | optional | A canonical BCP 47 tag to restrict the results to. |  |

### `MetadataQuery`

The query of `lookupMetadata`. `title` is at most 300 characters; `authors` has at most 20 names of at most 200 characters; `isbn` is an ISBN-10 or ISBN-13 with the hyphens and spaces already removed (a final `X` is allowed); `asin` is exactly 10 letters or digits.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `title` | `string` | required | The title to match. |  |
| `authors` | `readonly string[]` | required | The authors to match. |  |
| `isbn` | `string` | optional | An ISBN-10 or ISBN-13, digits only. |  |
| `asin` | `string` | optional | An ASIN: exactly 10 letters or digits. |  |

### `ItemId`

An item id: opaque, 1 to 256 characters.

```ts illustrative
type ItemId = string;
```

### `AcquireRequestMethod`

The only acquire method the host sends. Any other value is refused by the host before the plugin is called.

The values are `credit`.

### `AcquireOptions`

The third argument of `acquire`, always given. `confirmationToken` records one user confirmation for this plugin, this title and this cost: 22 base64url characters, single-use, good for 60 seconds. Use it as the store's idempotency key (for example an `Idempotency-Key` header) so that a repeat of the same call can never charge twice, and do not charge a call without it.

```ts illustrative
type AcquireOptions = {
    confirmationToken: string;
};
```

### `Availability`

What a title costs the user: `owned`, `free`, or an exact number of credits (an integer from 1 to 1000). A price in money is not supported: an object with a `price` key drops the item.

```ts illustrative
type Availability = 'owned' | 'free' | {
    readonly credits: number;
};
```

### `BookItem`

One title in a search result; also the base of details and metadata candidates.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `id` | `string` | required | Opaque, 1 to 256 characters. A duplicate id in one result drops the later item. |  |
| `title` | `string` | required | Display text, at most 300 code points (`titleMaxLength`). | `titleMaxLength`: 300 |
| `authors` | `readonly string[]` | required | At most 20 names (`maxPeople`) of at most 200 code points (`personNameMaxLength`); names beyond 20 are cut. | `maxPeople`: 20; `personNameMaxLength`: 200 |
| `narrators` | `readonly string[]` | optional | The names of the narrators, with the limits of `authors`. |  |
| `durationSeconds` | `number` | optional | An integer from 0 to 31536000 (`maxDurationSeconds`). | `maxDurationSeconds`: 31536000 seconds |
| `coverUrl` | `string` | optional | HTTPS, printable ASCII, at most 2048 characters, no user info, default port. |  |
| `availability` | [`Availability`](#availability) | required | What the title costs the user. |  |
| `tags` | `readonly string[]` | optional | Since API 1.4. Your own short tags for the title, such as `M4B` or `MP3`, shown beside the app's badges. At most 3 (`maxItemTags`) of at most 16 code points (`itemTagMaxLength`), one line of plain text each. A bad tag is dropped, never cut, and the item stays: an empty or longer one, a repeat (ignoring case), one that reads like a badge of the app (`Play`, `Owned`, `In library`, `In your library`, `Free`, `Free text`, anything with `credit`), and one that names a price or a currency. The app drops the whole list when the manifest declares an earlier `apiVersion`. | `maxItemTags`: 3; `itemTagMaxLength`: 16 |

Limits named above, from `policy/limits.json`:

- `titleMaxLength`: 300
- `maxPeople`: 20
- `personNameMaxLength`: 200
- `maxDurationSeconds`: 31536000 seconds
- `maxItemTags`: 3
- `itemTagMaxLength`: 16

### `SearchPage`

What `search` resolves to. At most 100 valid items are kept.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `items` | `readonly BookItem[]` ([`BookItem`](#bookitem)) | required | The titles of this page. |  |
| `nextPage` | `string` | optional | An opaque token of 1 to 512 characters (`pageTokenMaxLength`) for the next page; leave it out on the last page. | `pageTokenMaxLength`: 512 |

Limits named above, from `policy/limits.json`:

- `pageTokenMaxLength`: 512

### `Series`

The series of a title.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `name` | `string` | required | Display text, at most 200 code points. |  |
| `position` | `number` | optional | A number from 0 to 100000. |  |

### `Chapter`

A chapter. A list with more than 1000 chapters, or with one bad chapter, is dropped as a whole.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `title` | `string` | required | Display text, at most 300 code points. |  |
| `durationSeconds` | `number` | optional | An integer from 0 to 31536000. |  |

### `AcquireMethod`

How a title can be obtained: `free`, or `credit` (the user confirms the cost the item's `availability` reports).

The values are `free`, `credit`.

### `BookDetails`

What `getDetails` resolves to: the item, with an `id` equal to the requested id (else the whole result is rejected with `id-mismatch`), and these optional fields. An invalid optional field is dropped alone; the plugin is not faulted.

Has every field of [`BookItem`](#bookitem), and these:

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `description` | `string` | optional | At most 10000 code points. |  |
| `publisher` | `string` | optional | At most 200 code points. |  |
| `releaseDate` | `string` | optional | `YYYY`, `YYYY-MM` or `YYYY-MM-DD`. |  |
| `language` | `string` | optional | A canonical BCP 47 tag of at most 35 characters. |  |
| `series` | [`Series`](#series) | optional | The series the title belongs to. |  |
| `chapters` | `readonly Chapter[]` ([`Chapter`](#chapter)) | optional | The chapters, at most 1000 (`maxChapters`). | `maxChapters`: 1000 |
| `sampleUrl` | `string` | optional | The address of an audio sample: `https`, at most 2048 characters, printable ASCII, no user info, default port, and a host that matches `permissions.network` (a host outside it drops the field). |  |
| `sizeBytes` | `number` | optional | The total size of the download in bytes: an exact integer from 0 to 9007199254740991. |  |
| `acquireMethods` | `readonly AcquireMethod[]` ([`AcquireMethod`](#acquiremethod)) | optional | At most 16 entries are read; `credit` shows the confirm-and-acquire flow. |  |

Limits named above, from `policy/limits.json`:

- `maxChapters`: 1000

### `MetadataCandidate`

One candidate of `lookupMetadata`: an item with the details fields and a confidence. At most 10 are kept, sorted by `confidence`.

Has every field of [`BookDetails`](#bookdetails), and these:

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `confidence` | `number` | required | A number from 0 to 1. |  |

### `AccountSummary`

What `getAccount` resolves to (and `signIn` may). With `signedIn: false` the other fields are ignored. Report `creditBalance` in every signed-in answer, from live account data, as an integer number of credits: the host compares it with what the user confirmed and suspends the plugin on a drop it cannot explain.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `signedIn` | `boolean` | required | Whether the user has a session. With `false` the other fields are ignored. |  |
| `displayName` | `string` | optional | Display text, at most 200 code points. |  |
| `creditBalance` | `number` | optional | An integer, 0 or more. |  |
| `ownedCount` | `number` | optional | An integer, 0 or more. |  |

### `AcquireResult`

What `acquire` resolves to. The cost and the balance cannot be reported here.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `status` | `'owned' \| 'pending'` | required | `owned` when the title is now the user's, `pending` when the store has not finished yet. |  |

### `ProgressEntry`

One reading position.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `bookId` | `string` | required | An opaque id, distinct within one call. |  |
| `positionSeconds` | `number` | required | A finite number from 0 to 31536000. |  |
| `finished` | `boolean` | required | Whether the user finished the book. |  |
| `updatedAt` | `string` | required | RFC 3339 with `Z` or an offset, at most 40 characters, year 1000 to 2999, at most one day ahead of the host clock. |  |

### `PushProgressResult`

What `pushProgress` resolves to: an integer from 0 up to the number of entries pushed.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `accepted` | `number` | required | How many of the pushed entries the store accepted. |  |

### `ContentKeyScheme`

The content key schemes: `aes-128-ctr` (16-byte key, 16-byte IV), `aes-256-ctr` (32, 16), `aes-256-gcm` (32, 12, 16-byte tag). Case-sensitive.

The values are `aes-128-ctr`, `aes-256-ctr`, `aes-256-gcm`.

### `ContentKeyBase`

The fields every content key has. Key and IVs are standard base64 (RFC 4648, with padding) of exactly the scheme's length, and are registered as secrets.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `scheme` | [`ContentKeyScheme`](#contentkeyscheme) | required | The cipher scheme. |  |
| `key` | `string` | required | The key, standard base64 of the scheme's key length. |  |

### `ContentKey`

How the files are encrypted. Either one IV for all files (`iv`), or every file carries its own `iv` and `perFile` is `true` (and `iv` is left out here). An unknown scheme fails with `unsupported-cipher`.

```ts illustrative
type ContentKey = (ContentKeyBase & {
    iv: string;
    perFile?: false | null | undefined;
}) | (ContentKeyBase & {
    perFile: true;
    iv?: null | undefined;
});
```

### `DescriptorHeaders`

Request headers the host sends for a file. At most 16; names are tokens of at most 64 characters, unique ignoring case, values visible ASCII of at most 4096 characters; host-owned and `proxy-*` names are refused.

```ts illustrative
interface DescriptorHeaders {
    readonly [name: string]: string;
}
```

### `DownloadFile`

One file of an audio download.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `url` | `string` | required | HTTPS, on `permissions.network`; no two files share a URL. |  |
| `sizeBytes` | `number` | required | An integer from 1 to 68719476736 (17 or more with `aes-256-gcm`); all files together stay within the maximum. |  |
| `mimeType` | `string` | required | `type/subtype`, lower case, at most 255 characters. |  |
| `sha256` | `string` | optional | Exactly 64 lower-case hex digits: the SHA-256 of the file as served. |  |
| `headers` | [`DescriptorHeaders`](#descriptorheaders) | optional | Request headers the host sends for this file. |  |
| `iv` | `string` | optional | Base64 of the cipher's IV length; only when the content key has `perFile: true`. |  |

### `DownloadDescriptor`

What `getDownload` resolves to. All or nothing: any problem (except `chapters`, which is dropped alone) rejects the descriptor with `plugin-fault` reason `invalid-descriptor`.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `files` | `readonly DownloadFile[]` ([`DownloadFile`](#downloadfile)) | required | 1 to 1000 files. |  |
| `chapters` | `readonly Chapter[]` ([`Chapter`](#chapter)) | optional | The chapters of the download, at most 1000 (`maxChapters`). | `maxChapters`: 1000 |
| `contentKey` | [`ContentKey`](#contentkey) | optional | How the files are encrypted; leave it out for plain files. |  |
| `expiresAt` | `string` | optional | RFC 3339: when the descriptor needs a refresh. Within 60 seconds of a transfer start the host calls `getDownload` again first. |  |

Limits named above, from `policy/limits.json`:

- `maxChapters`: 1000

### `TextFormat`

The text formats, always lower case: `epub` (an EPUB book), `mobi` (a Kindle file) and `txt` (plain text). Any other value is refused: in a `formats` entry the entry is removed, in a descriptor the whole descriptor is rejected.

The values are `epub`, `mobi`, `txt`.

### `TextFormatOffer`

One format a text is offered in. A repeated format is removed (the first entry stays); at most 16 entries (`maxTextFormatEntries`) are read, and an entry that is not valid is removed while the item is kept.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `format` | [`TextFormat`](#textformat) | required | The format on offer. |  |
| `sizeBytes` | `number` | optional | The size of the file in bytes, a non-negative integer. A value that is not one is ignored (the size is unknown) and the entry is kept. |  |
| `label` | `string` | optional | Display text, at most 100 characters (`textFormatLabelMaxLength`), such as "EPUB with images". An invalid label is dropped and the entry is kept. | `textFormatLabelMaxLength`: 100 |

Limits named above, from `policy/limits.json`:

- `maxTextFormatEntries`: 16
- `textFormatLabelMaxLength`: 100

### `TextItem`

One text of `searchTexts`. It has no price or credit cost: `availability` and `price` must not be given (any non-null value drops the item). An item without a valid `id`, `title`, `authors` or `formats` is dropped; unknown fields are ignored.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `id` | `string` | required | Opaque, 1 to 256 characters; it is passed back as the `id` of `getTextDownload`. The ids of one page are distinct. |  |
| `title` | `string` | required | Display text, at most 300 code points (`titleMaxLength`). | `titleMaxLength`: 300 |
| `authors` | `readonly string[]` | required | At most 20 names (`maxPeople`) of at most 200 code points (`personNameMaxLength`). The list may be empty. | `maxPeople`: 20; `personNameMaxLength`: 200 |
| `language` | `string` | optional | A BCP 47 tag; the host keeps it in canonical case. A tag that is not valid is dropped and the item is kept. |  |
| `formats` | `readonly TextFormatOffer[]` ([`TextFormatOffer`](#textformatoffer)) | required | The formats the text is offered in. At least one valid entry is needed, else the item is dropped. |  |
| `availability` | `null \| undefined` | optional | Must not be given: a text has no availability. A non-null value drops the item (`unsupported-availability`). |  |
| `price` | `null \| undefined` | optional | Must not be given: a text has no price. A non-null value drops the item (`unsupported-availability`). |  |

Limits named above, from `policy/limits.json`:

- `titleMaxLength`: 300
- `maxPeople`: 20
- `personNameMaxLength`: 200

### `TextSearchPage`

What `searchTexts` resolves to. At most 100 items are kept (`maxTextSearchItems`); the rest are cut and the result is not a fault.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `items` | `readonly TextItem[]` ([`TextItem`](#textitem)) | required | The texts of this page, at most 100 (`maxTextSearchItems`). | `maxTextSearchItems`: 100 |
| `nextPage` | `string` | optional | An opaque token of 1 to 512 characters (`pageTokenMaxLength`) for the next page; leave it out on the last page. The host keeps no paging state. | `pageTokenMaxLength`: 512 |

Limits named above, from `policy/limits.json`:

- `maxTextSearchItems`: 100
- `pageTokenMaxLength`: 512

### `TextDownloadFile`

The one file of a text download.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `url` | `string` | required | HTTPS, on a host of `permissions.network`; the host refuses any other URL and rejects the descriptor. |  |
| `sizeBytes` | `number` | optional | An integer from 1 to 104857600 (100 MiB, `maxTextDownloadBytes`) when given; another value rejects the descriptor. | `maxTextDownloadBytes`: 104857600 bytes |
| `sha256` | `string` | optional | Exactly 64 hex digits, kept in lower case: the SHA-256 of the file as served. |  |
| `headers` | [`DescriptorHeaders`](#descriptorheaders) | optional | Request headers the host sends for the file, under the same rules as the headers of `getDownload`; a forbidden header rejects the descriptor (`forbidden-header`). |  |

Limits named above, from `policy/limits.json`:

- `maxTextDownloadBytes`: 104857600 bytes

### `TextDownloadDescriptor`

What `getTextDownload` resolves to. `format` must equal the requested format. A `contentKey` at any non-null value rejects the descriptor. Every problem rejects the whole descriptor: the call fails with `plugin-fault` reason `invalid-descriptor`, and the plugin never sees that code.

| Field | Type | Required | Description | Limits |
| --- | --- | --- | --- | --- |
| `file` | [`TextDownloadFile`](#textdownloadfile) | required | The file to download: exactly one. A `files` list is refused. |  |
| `format` | [`TextFormat`](#textformat) | required | The format of the file; it must equal the requested one (else the descriptor is rejected as `format-mismatch`). |  |
| `expiresAt` | `string` | optional | RFC 3339; a past date is accepted. Within 60 seconds of a transfer start the host calls `getTextDownload` again first. |  |
| `contentKey` | `null \| undefined` | optional | Must not be given: a text download is never encrypted. Any non-null value rejects the descriptor (`content-key-not-allowed`); null counts as absent. |  |
