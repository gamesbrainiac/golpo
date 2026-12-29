# Spec Delta

## Purpose

Defines the versioned contract between Golpo and a plugin: the host services a plugin may call (all capability- and permission-gated), the entry points a plugin implements for each capability and the data they return, and the shared error taxonomy, so that catalogue, account, download and sync features can be built against any conforming plugin.

## ADDED Requirements

### Requirement: Host API surface and versioning
The host SHALL expose to each plugin a single frozen `host` object with `apiVersion`, `fetch`, `storage`, `secureStorage` (only with that permission), `auth` (only with the `account` capability), `settings`, `crypto`, `log` and `PluginError`, and nothing else. API version 1.0 is defined here. Minor versions SHALL only add optional members; removals or semantic changes SHALL require a new major. A plugin SHALL see only members present in the API minor it declares.

#### Scenario: Host object is frozen
- **WHEN** a plugin assigns `host.fetch = myFetch` or adds a property to `host`
- **THEN** the assignment has no effect and the host's own calls are unaffected

#### Scenario: Plugin sees its negotiated version
- **WHEN** a plugin declaring `apiVersion` `1.0` reads `host.apiVersion`
- **THEN** it reads `"1.0"` even if the app supports a newer minor

#### Scenario: Secure storage absent without permission
- **WHEN** a plugin without the secure-storage permission reads `host.secureStorage`
- **THEN** it is `undefined`

#### Scenario: Sign-in absent without the account capability
- **WHEN** a plugin that does not declare `account` reads `host.auth`
- **THEN** it is `undefined` and no sign-in sheet can be opened by that plugin

### Requirement: Allowlisted fetch
`host.fetch(url, { method, headers, body, responseType })` SHALL perform an HTTPS request only when the URL's host matches the plugin's declared network permissions, and SHALL resolve to `{ status, headers, url, body }` where `body` is text, parsed JSON or base64 bytes per `responseType`. Any other URL MUST reject with `network` reason `domain-not-allowed` without any connection attempt.

#### Scenario: Allowed domain succeeds
- **WHEN** a plugin allowed `librivox.org` fetches `https://librivox.org/api/feed/audiobooks?title=dracula`
- **THEN** the promise resolves with the response status, headers and body

#### Scenario: Undeclared domain is refused
- **WHEN** the same plugin fetches `https://evil.example/collect?d=...`
- **THEN** the promise rejects with `network` reason `domain-not-allowed` and no DNS lookup or connection is made

#### Scenario: Plain HTTP is refused
- **WHEN** a plugin fetches `http://librivox.org/`
- **THEN** the promise rejects with `network` reason `insecure-scheme`

### Requirement: Plugin-set User-Agent
The host SHALL send a `User-Agent` header set by the plugin unchanged when it is at most 256 printable ASCII characters, and otherwise SHALL send its default `Golpo/<app version> (plugin <plugin id>)`. The plugin's User-Agent SHALL NOT be used for any request the host makes on its own behalf.

#### Scenario: Plugin User-Agent passed through
- **WHEN** a plugin fetches an allowed URL with header `User-Agent: GolpoGutenberg/1.0 (+https://example.org/contact)`
- **THEN** the server receives exactly that User-Agent

#### Scenario: Default User-Agent
- **WHEN** a plugin sets no User-Agent, or one with control characters
- **THEN** the server receives `Golpo/<app version> (plugin <plugin id>)`

### Requirement: Fetch redirect and address safety
The host SHALL follow at most 5 redirects and MUST re-check every hop against the allowlist and the HTTPS rule, rejecting with `domain-not-allowed` on the first hop that fails. The host MUST refuse connections whose resolved address is loopback, link-local, private, CGNAT, multicast or unspecified, including such IPv4 addresses embedded in IPv4-mapped IPv6 or NAT64 addresses. On a redirect to a different host only the caller's `Accept`, `Accept-Language`, `User-Agent`, `Range`, `If-Range`, `If-Match`, `If-None-Match`, `If-Modified-Since` and `If-Unmodified-Since` headers SHALL go along; the host MUST drop every other header the plugin set, for the rest of the request. The host MUST NOT send a request body to a different host: it SHALL NOT follow a redirect that would, and SHALL return that 3xx answer to the plugin.

#### Scenario: Redirect off the allowlist is blocked
- **WHEN** an allowed URL responds with a redirect to `https://tracker.example/`
- **THEN** the promise rejects with `network` reason `domain-not-allowed` and the redirect target is not contacted

#### Scenario: DNS rebinding to a private address is blocked
- **WHEN** an allowlisted host name resolves to `10.0.0.5`
- **THEN** the promise rejects with `network` reason `address-not-allowed`

#### Scenario: Embedded private address is blocked
- **WHEN** an allowlisted host name resolves only to `::ffff:127.0.0.1` or `64:ff9b::a00:5`
- **THEN** the promise rejects with `network` reason `address-not-allowed` and no connection is made

#### Scenario: Authorization is not forwarded to another host
- **WHEN** a request to `api.example.org` carrying an `Authorization` header redirects to the allowlisted `cdn.example.org`
- **THEN** the redirected request carries no `Authorization` header

#### Scenario: Only safe headers follow a redirect to another host
- **WHEN** a request to `api.example.org` with the headers `X-Api-Key` and `Accept` redirects to the allowlisted `cdn.example.org`
- **THEN** the redirected request carries `Accept` and no `X-Api-Key` header

#### Scenario: Request body is not sent to another host
- **WHEN** a `POST` with a body to `api.example.org` is answered with a 307 redirect to the allowlisted `cdn.example.org`
- **THEN** `cdn.example.org` receives no request and the plugin gets the 307 answer

### Requirement: Fetch limits and isolation
Each `host.fetch` SHALL be limited to a 10 MB response, a 20 second timeout, and 6 concurrent requests per plugin. Cookies SHALL be kept in a jar private to the plugin and wiped with it. The host MUST strip or refuse caller-set `Host`, `Cookie` for non-allowlisted domains, `Proxy-*` and hop-by-hop headers.

#### Scenario: Oversized response is cut off
- **WHEN** an allowed server streams a 50 MB body
- **THEN** the host stops reading at 10 MB and rejects with `network` reason `response-too-large`

#### Scenario: Cookies are not shared between plugins
- **WHEN** plugin A receives a `Set-Cookie` from `example.org` and plugin B, also allowed `example.org`, fetches the same site
- **THEN** plugin B's request carries no cookie from plugin A

#### Scenario: Offline fetch fails cleanly
- **WHEN** the device has no connectivity and a plugin calls `host.fetch`
- **THEN** the promise rejects promptly with `network` reason `offline`

### Requirement: Private key-value storage
`host.storage` SHALL provide `get(key)`, `set(key, value)`, `remove(key)` and `keys()` over JSON values in a namespace private to the plugin, limited to 1 MB total and 256-character keys. Data SHALL persist across app restarts and plugin updates and be wiped when the plugin is removed.

#### Scenario: Value persists across restart
- **WHEN** a plugin stores `lastPage = 3` and the app restarts
- **THEN** `host.storage.get('lastPage')` resolves to `3`

#### Scenario: Namespaces are private
- **WHEN** plugin B calls `host.storage.get('lastPage')` after plugin A stored it
- **THEN** plugin B receives `null`

#### Scenario: Quota exceeded
- **WHEN** a plugin's `set` would take its storage above 1 MB
- **THEN** the call rejects with `plugin-fault` reason `storage-quota` and existing data is unchanged

### Requirement: Private secure storage
`host.secureStorage` SHALL provide `get(key)`, `set(key, value)` and `remove(key)` over string values (at most 32 entries of 8 KB) stored in the platform keychain or keystore under a namespace private to the plugin. Values SHALL not be included in device backups that leave the device and SHALL be wiped when the plugin is removed or signs out through the host.

#### Scenario: Token stored in the keychain
- **WHEN** an account plugin calls `host.secureStorage.set('refresh', token)`
- **THEN** the value is stored in the platform secure store and not in the app database or plugin storage

#### Scenario: Another plugin cannot read the token
- **WHEN** a different plugin with secure storage calls `host.secureStorage.get('refresh')`
- **THEN** it receives `null`

### Requirement: Host-mediated sign-in flow
`host.auth.openSignIn({ url, captureCookies })` SHALL open a host-owned sign-in sheet on an HTTPS URL whose host is one of the plugin's declared sign-in domains and resolve with `{ callbackUrl, cookies }` when navigation reaches `host.auth.callbackUrl`. The plugin MUST NOT inject script into, read, or observe input on the sign-in pages; `cookies` SHALL contain only the named cookies of its sign-in domains. While `acquire` of the plugin runs, `openSignIn` SHALL reject with `auth-required` reason `sign-in-during-acquire` and open nothing, whatever `apiVersion` the plugin declares: the user confirmed the spend for the account that is signed in. This is a security fix, not a new minor.

#### Scenario: Successful sign-in returns only the callback
- **WHEN** the user completes sign-in and the page redirects to `host.auth.callbackUrl` with `?code=abc`
- **THEN** the promise resolves with that callback URL and the plugin never receives the typed username or password

#### Scenario: Sign-in URL outside the sign-in domains
- **WHEN** a plugin calls `openSignIn` with a URL on a network domain that is not one of its sign-in domains
- **THEN** the call rejects with `plugin-fault` reason `sign-in-domain-not-allowed` and no sheet opens

#### Scenario: Any account plugin may capture named cookies
- **WHEN** an account plugin asks to capture the cookie `session` and sign-in completes on its sign-in domain
- **THEN** the result carries only the `session` cookie of that domain

#### Scenario: User cancels sign-in
- **WHEN** the user closes the sign-in sheet
- **THEN** the promise rejects with `auth-required` reason `cancelled`

#### Scenario: No sign-in while a credit is spent
- **WHEN** a plugin calls `openSignIn` from inside `acquire`
- **THEN** the call rejects with `auth-required` reason `sign-in-during-acquire` and no sheet opens

#### Scenario: Navigation leaves the sign-in domains
- **WHEN** a sign-in page navigates to a domain that is not one of the plugin's sign-in domains
- **THEN** the host shows the destination domain in the address bar of the sheet and returns no cookies for that domain to the plugin

#### Scenario: Sign-in sheet is accessible
- **WHEN** a screen reader user opens the sign-in sheet
- **THEN** the sheet announces "Sign in to <plugin name>", shows the current domain as readable text, and its close button has a 44 pt target and the label "Cancel sign-in"

### Requirement: Sign-in callback address per flavour
`host.auth.callbackUrl` SHALL be a read-only address unique to the app flavour and the plugin, `golpo-plugin://callback/<plugin id>` in the store flavour and `golpo-open-plugin://callback/<plugin id>` in the open flavour, so that two installed flavours never receive each other's callbacks. Plugins SHALL send this address to their store as the redirect address.

#### Scenario: Open flavour callback
- **WHEN** a plugin `org.example.store` reads `host.auth.callbackUrl` in the open flavour
- **THEN** it reads `golpo-open-plugin://callback/org.example.store`

#### Scenario: Callback for another plugin is ignored
- **WHEN** a sign-in sheet for plugin A reaches the callback address of plugin B
- **THEN** the sheet does not complete and plugin A receives no callback URL

### Requirement: Unverified account plugins warn at every sign-in
Before each sign-in sheet of an unverified plugin opens, the host SHALL show its own warning naming the plugin and the sign-in domain and stating that Golpo cannot confirm who made the plugin or what it does with the account, and SHALL open the sheet only after the user taps "Continue to sign in". No setting skips this warning.

#### Scenario: Warning before sign-in
- **WHEN** an unverified account plugin calls `host.auth.openSignIn`
- **THEN** the host shows the warning and opens the sign-in page only after "Continue to sign in"

#### Scenario: Warning declined
- **WHEN** the user taps Cancel on the warning
- **THEN** no page is loaded and the call rejects with `auth-required` reason `cancelled`

#### Scenario: First-party plugins sign in directly
- **WHEN** a first-party account plugin calls `host.auth.openSignIn`
- **THEN** the sign-in sheet opens without the warning

### Requirement: Settings and logging services
`host.settings.get(key)` and `host.settings.all()` SHALL return the user's current values for the plugin's declared settings, falling back to declared defaults. `host.log.debug|info|warn|error(message, fields)` SHALL append to the plugin's own log subject to size limits and redaction.

#### Scenario: Default setting returned
- **WHEN** the user has never changed `region` and the plugin calls `host.settings.get('region')`
- **THEN** it receives the declared default `us`

#### Scenario: Undeclared setting key
- **WHEN** a plugin calls `host.settings.get('adminMode')` for an undeclared key
- **THEN** it receives `undefined`

### Requirement: Cryptographic helpers
Every plugin SHALL have `host.crypto`, with no permission. `host.crypto.randomBytes(length)` SHALL resolve to `length` bytes, for an integer `length` from 1 to `maxCryptoRandomBytes` (1024), taken from the platform's secure random generator on the host side of the bridge, never from the JavaScript engine; the plugin SHALL have no way to seed or observe the generator, and `Math.random` is not changed. `host.crypto.sha256(data)` SHALL resolve to the SHA-256 digest of `data`: a string, hashed as its UTF-8 bytes, or `{ base64 }` bytes, of at most `maxCryptoHashInputBytes` (64 KiB), a larger input being refused before it is hashed. Bytes cross the bridge as standard base64 text with padding, as in `host.fetch`. A bad argument SHALL be refused with `plugin-fault` reason `invalid-argument`. Neither call SHALL write its input or output to the plugin's log.

#### Scenario: Random bytes of the requested length
- **WHEN** a plugin calls `host.crypto.randomBytes(32)`
- **THEN** it receives the base64 text of exactly 32 bytes

#### Scenario: Two random calls differ
- **WHEN** a plugin calls `host.crypto.randomBytes(32)` twice
- **THEN** the two results differ

#### Scenario: Random length out of range is refused
- **WHEN** a plugin calls `host.crypto.randomBytes` with 0 or 1025
- **THEN** the call rejects with `plugin-fault` reason `invalid-argument`

#### Scenario: Known SHA-256 answer
- **WHEN** a plugin calls `host.crypto.sha256('abc')`
- **THEN** it receives the base64 text of the digest `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`

#### Scenario: Crypto needs no permission
- **GIVEN** a plugin whose manifest declares no network domain, no secure storage and no account capability
- **WHEN** it calls `host.crypto.randomBytes(16)` and `host.crypto.sha256('')`
- **THEN** both calls succeed

### Requirement: Entry points are gated by capability
The host SHALL invoke only entry points belonging to capabilities the plugin declared and the user has not disabled: `search` and `getDetails` (search), `getDownload` (source), `signIn`, `signOut`, `getAccount` and `acquire` (account), `lookupMetadata` (metadata), `pushProgress` and `pullProgress` (progress-sync), `searchTexts` and `getTextDownload` (texts). Every entry point SHALL be an exported async function.

#### Scenario: Undeclared entry point is never called
- **WHEN** a plugin declaring only `search` also exports `acquire`
- **THEN** the host never calls `acquire` and the plugin is never offered as an acquisition route

#### Scenario: Texts entry points need the texts capability
- **WHEN** a plugin declaring only `search` and `source` exports `searchTexts` and `getTextDownload`
- **THEN** the host never calls them and the plugin is never offered as a source of companion texts

#### Scenario: Disabled texts plugin is not called
- **WHEN** the user has disabled a plugin that declares `texts`
- **THEN** the host does not call `searchTexts` or `getTextDownload` on it

### Requirement: Search contract
`search(query, page)` SHALL receive `{ text, author?, narrator? }` and an opaque page token (or `null` for the first page) and resolve to `{ items, nextPage }`. Each item SHALL have a stable `id`, `title`, `authors`, optional `narrators`, optional `durationSeconds`, optional HTTPS `coverUrl`, and `availability` of `owned`, `free`, or `{ credits: n }`. Prices and money amounts are not supported. Items failing validation, including any with a `price` availability, SHALL be dropped individually.

Since API 1.4 an item MAY have `tags`: at most 3 short words of the plugin, each at most 16 characters of plain text on one line, cleaned like other plugin text. The host SHALL drop, never cut, a tag that is empty, longer, a repeat (ignoring case), one that repeats a badge of Golpo ("Play", "Owned", "In library", "In your library", "Free", "Free text", or any with the word "credit" or "credits"), and one that names a price or a currency. The item SHALL be kept, and the plugin log SHALL say why, with one entry per result. The `tags` of a plugin that declares an earlier API SHALL be dropped as a whole.

#### Scenario: Valid first page
- **WHEN** the host calls `search({ text: 'dracula' }, null)` and the plugin returns 20 valid items and `nextPage: 'p2'`
- **THEN** the host receives 20 results and can request the next page with `'p2'`

#### Scenario: Invalid item is dropped
- **WHEN** one of 20 returned items has no `title`
- **THEN** the host keeps the other 19 and logs the dropped item to the plugin log

#### Scenario: Price availability is rejected
- **WHEN** a plugin returns an item with `availability: { price: { amount: 9.99, currency: 'USD' } }`
- **THEN** the host drops that item, logs it to the plugin log, and displays no price

#### Scenario: Item tags are kept
- **WHEN** a plugin that declares API 1.4 returns an item with the tags "M4B" and "Unabridged"
- **THEN** the host keeps both tags in that order

#### Scenario: Bad item tag is dropped
- **WHEN** a plugin that declares API 1.4 returns an item with the tags "Owned", "$5", "Longer than sixteen" and "M4B"
- **THEN** the host keeps the item with the tag "M4B" only, and one plugin log entry gives the reasons

#### Scenario: Item tags need API 1.4
- **WHEN** a plugin that declares API 1.3 returns an item with the tag "M4B"
- **THEN** the host keeps the item without tags and logs that they need a newer API

#### Scenario: Stable ids
- **WHEN** the same query is repeated
- **THEN** the same book is returned with the same `id`

### Requirement: Details contract
`getDetails(id)` SHALL resolve to the search item fields plus optional `description`, `publisher`, `releaseDate`, `language`, `series` with position, `chapters` with titles and durations, `sampleUrl` (HTTPS on the allowlist), `sizeBytes` (total download size, non-negative integer), and `acquireMethods` listing `free` or `credit`; any other method is ignored. An invalid `sampleUrl` or `sizeBytes` SHALL be dropped and logged.

#### Scenario: Sample and size passed through
- **WHEN** `getDetails` returns `sampleUrl` on an allowlisted HTTPS host and `sizeBytes: 412000000`
- **THEN** the host receives both values

#### Scenario: Invalid sample dropped
- **WHEN** `getDetails` returns a `sampleUrl` on an undeclared domain or a negative `sizeBytes`
- **THEN** the host drops that field, keeps the rest of the details and logs the drop

#### Scenario: Details for a credit book
- **WHEN** the host calls `getDetails('B001')` on an account plugin
- **THEN** it receives the description, chapter list and `acquireMethods: ['credit']`

#### Scenario: Unknown id
- **WHEN** `getDetails` is called with an id the store no longer lists
- **THEN** the plugin rejects with `not-entitled` reason `not-found` and the host shows "This title is no longer available"

### Requirement: Account contract
`signIn()` SHALL drive the host sign-in flow and store tokens in secure storage; `signOut()` SHALL revoke or forget tokens; `getAccount()` SHALL resolve to `{ signedIn, displayName?, creditBalance?, ownedCount? }`. After `signOut` resolves, the host SHALL wipe the plugin's secure storage.

#### Scenario: Account summary after sign-in
- **WHEN** a signed-in account plugin's `getAccount()` resolves
- **THEN** the host receives `signedIn: true`, the display name, credit balance and owned count

#### Scenario: Expired session
- **WHEN** the store rejects the stored token during `getAccount`
- **THEN** the plugin rejects with `auth-required` and the host shows the account as signed out with a "Sign in again" action

### Requirement: Host-confirmed acquisition
The host SHALL call `acquire(id, method, { confirmationToken })` only after its own confirmation naming the title, the plugin and the exact credit cost from `getDetails` has been confirmed by the user. No setting, in the app or a plugin, skips it. The only valid `method` is `credit`; anything else is a plugin fault. `confirmationToken` is single-use; `acquire` resolves to `{ status: 'owned' | 'pending' }`.

#### Scenario: Acquisition after confirmation
- **WHEN** the user confirms "Use 1 credit for Dracula from Mock Store"
- **THEN** the host calls `acquire('B001', 'credit', { confirmationToken })` once with a fresh token

#### Scenario: No confirmation, no call
- **WHEN** the user dismisses the confirmation sheet
- **THEN** `acquire` is not called

#### Scenario: Retry requires a fresh confirmation
- **WHEN** an `acquire` call fails with `network` and the user taps "Try again"
- **THEN** the host shows the confirmation again and calls `acquire` with a new token, never reusing the spent one

#### Scenario: Non-credit method rejected
- **WHEN** the host or a plugin attempts `acquire('B001', 'purchase')`
- **THEN** the call is rejected as a `plugin-fault` and no spend is recorded

#### Scenario: Acquisition is never initiated from other entry points
- **WHEN** a plugin's `search` or `getDetails` result claims a title became `owned` that was not owned before
- **THEN** the host does not record any purchase, does not show a spend, and treats the title as owned only after `getAccount` or `getDownload` confirms entitlement

#### Scenario: Confirmation sheet is accessible
- **WHEN** a screen reader focuses the confirmation sheet
- **THEN** it announces the title, plugin name and cost, and the confirm and cancel buttons are at least 44 pt with labels that include the cost

### Requirement: Credit balance monitoring
A plugin calling its store directly cannot be fully prevented. The host SHALL record `creditBalance` from `getAccount` before and after every `acquire` and at each account refresh. A drop with no confirmed acquisition, or larger than the confirmed cost, SHALL suspend the plugin, alert the user naming the plugin and the credits lost, and keep it suspended until the user re-enables it.

#### Scenario: Confirmed spend is expected
- **WHEN** the balance drops from 3 to 2 after a confirmed 1-credit acquisition
- **THEN** the plugin stays enabled and no alert is shown

#### Scenario: Unexplained drop suspends the plugin
- **WHEN** the balance drops from 3 to 1 between two account refreshes with no acquisition
- **THEN** the plugin is suspended and the user sees "Mock Store used 2 credits without your confirmation"

#### Scenario: Drop larger than confirmed
- **WHEN** the user confirmed 1 credit and the balance afterwards is 3 lower
- **THEN** the plugin is suspended and the alert names the 2 unconfirmed credits

#### Scenario: Alert is accessible
- **WHEN** a screen reader focuses the alert
- **THEN** it reads the plugin name and credits lost, and the "Review plugin" action has a 44 pt target

### Requirement: Download descriptor contract
`getDownload(id)` SHALL resolve to a descriptor `{ files, chapters?, contentKey?, expiresAt? }` where each file has an HTTPS `url` on the plugin's allowlist, optional `headers`, `sizeBytes`, optional `sha256`, and `mimeType`. The plugin SHALL never receive file handles or paths; the host performs all downloading and writing.

#### Scenario: DRM-free multi-file descriptor
- **WHEN** a LibriVox-style plugin returns 12 MP3 file entries with sizes and chapter titles
- **THEN** the host accepts the descriptor for hand-off to the download manager

#### Scenario: File URL outside the allowlist
- **WHEN** a descriptor contains a file URL on a domain the plugin did not declare
- **THEN** the host rejects the whole descriptor with `plugin-fault` reason `invalid-descriptor`

#### Scenario: Not entitled
- **WHEN** the user does not own the requested title
- **THEN** the plugin rejects with `not-entitled` and the host offers the acquisition methods instead of downloading

### Requirement: Content-key descriptors
A descriptor MAY include `contentKey: { scheme, key, iv?, perFile? }` where `scheme` is one of the host-implemented standard ciphers `aes-128-ctr`, `aes-256-ctr` or `aes-256-gcm`. The host SHALL decrypt with its own implementation, store the key only in secure storage scoped to that book, and MUST reject any other scheme. Plugins SHALL never receive downloaded bytes to transform.

#### Scenario: Supported scheme accepted
- **WHEN** a descriptor declares `scheme: 'aes-256-gcm'` with a 32 byte key and 12 byte IV
- **THEN** the host accepts it and stores the key in secure storage tied to the book

#### Scenario: Custom decryption scheme rejected
- **WHEN** a descriptor declares `scheme: 'plugin-js'` or supplies a decryption function
- **THEN** the host rejects the descriptor with `plugin-fault`: reason `unsupported-cipher` for the declared scheme, and reason `invalid-output` for a decryption function, because a function cannot cross the sandbox as JSON data

#### Scenario: Key never logged
- **WHEN** a descriptor with a content key is processed
- **THEN** no log entry contains the key bytes

### Requirement: Metadata contract
`lookupMetadata({ title, authors, isbn?, asin? })` SHALL resolve to at most 10 candidates, each with the details fields and a `confidence` between 0 and 1. The host SHALL only apply a candidate after user choice or when the caller requested automatic matching above a threshold.

#### Scenario: Candidates returned
- **WHEN** the host looks up metadata for "Dracula" by "Bram Stoker"
- **THEN** it receives up to 10 candidates ordered by confidence

#### Scenario: Too many candidates
- **WHEN** a plugin returns 50 candidates
- **THEN** the host keeps the first 10 and logs the truncation

### Requirement: Import-time metadata enrichment
After books imported from the device are saved, the host SHALL look each one up with every enabled, not suspended plugin that declares `metadata`, sending only the book's title and author, one book at a time and without delaying, failing or reporting on the import. When the best candidate's confidence is at least the host threshold of 0.8, the host SHALL fill only the details the book lacks (an empty author, a missing cover) and SHALL NOT replace the title, an embedded value or a value the user has edited. Below the threshold the book SHALL stay unchanged and the candidates SHALL be kept for the user to choose. A failed lookup (offline, rate-limited, plugin error, timeout) SHALL leave the book as imported, show no error and not be retried automatically. Books acquired through a plugin and books imported before enrichment existed SHALL NOT be looked up automatically.

#### Scenario: Confident match fills missing details
- **WHEN** an untagged file "dracula.mp3" is imported and the metadata plugin's best candidate "Dracula" by "Bram Stoker" with a cover has confidence 0.9
- **THEN** the book gets the author "Bram Stoker" and the candidate's cover and keeps the title "dracula"

#### Scenario: Embedded details are kept
- **WHEN** a book tagged with the author "Bram Stoker" is imported and the best candidate names the author "B. Stoker" with confidence 0.95
- **THEN** the book's author stays "Bram Stoker"

#### Scenario: Enrichment does not delay the import
- **WHEN** a book is imported and the metadata plugin takes 20 seconds to answer
- **THEN** the import finishes and the book is in the library before the lookup ends

#### Scenario: Failed lookup leaves the book as imported
- **WHEN** a book is imported while the device is offline
- **THEN** the book keeps its embedded details, no error is shown and no lookup for it is made later without the user asking

#### Scenario: The user's edit wins over a late match
- **WHEN** the user sets the author of a just-imported book to "Stoker" while its lookup is running and the lookup then returns a confident match
- **THEN** the author stays "Stoker"

### Requirement: Progress-sync contract
`pushProgress(entries)` SHALL receive `[{ bookId, positionSeconds, finished, updatedAt }]` for books acquired through that plugin only and resolve to `{ accepted }`; `pullProgress(since)` SHALL resolve to entries changed after `since`. The host SHALL resolve conflicts by latest `updatedAt` and SHALL never pass books from other sources.

#### Scenario: Only the plugin's own books are pushed
- **WHEN** the library has books from LibriVox and the Mock Store plugin and progress sync runs for Mock Store
- **THEN** `pushProgress` receives only Mock Store books

#### Scenario: Offline sync deferred
- **WHEN** progress sync is due and the device is offline
- **THEN** the host does not call the plugin and retries when connectivity returns

### Requirement: Text search contract
`searchTexts(query, page)` SHALL receive `{ text, author?, language? }` and an opaque page token (or `null`) and resolve to `{ items, nextPage }`. Each item SHALL have a stable `id`, `title`, `authors`, optional BCP 47 `language` and a non-empty `formats` list of `{ format: 'epub' | 'mobi' | 'txt', sizeBytes?, label? }`. Text items carry no availability, price or credit cost. Invalid items SHALL be dropped individually.

#### Scenario: Valid first page of texts
- **WHEN** the host calls `searchTexts({ text: 'dracula' }, null)` and the plugin returns 20 valid items and `nextPage: 'p2'`
- **THEN** the host receives 20 text results, each with its formats, and can request the next page with `'p2'`

#### Scenario: Unknown format is removed
- **WHEN** an item lists formats `epub` and `pdf`
- **THEN** the host keeps the item with only the `epub` format and logs the removed entry to the plugin log

#### Scenario: Item with no usable format is dropped
- **WHEN** an item lists only `pdf` and `azw3`
- **THEN** the host drops the item and logs it to the plugin log

#### Scenario: Price or credit cost is rejected
- **WHEN** a text item includes an `availability` of `{ credits: 1 }` or a `price`
- **THEN** the host drops that item, logs it, and displays no price or cost

#### Scenario: Invalid size is ignored
- **WHEN** a format entry has a negative or non-integer `sizeBytes`
- **THEN** the host treats the size as unknown and keeps the entry

#### Scenario: Stable text ids
- **WHEN** the same text query is repeated
- **THEN** the same text is returned with the same `id`

### Requirement: Text download descriptor contract
`getTextDownload(id, format)` SHALL resolve to `{ file, format, expiresAt? }` where `file` is exactly one HTTPS `url` on the plugin's allowlist with optional `headers`, `sizeBytes` and `sha256`, and `format` equals the requested `epub`, `mobi` or `txt`. A descriptor MUST NOT carry a `contentKey` (DRM-protected ebooks are unsupported), MUST NOT declare more than 100 MB, and gives the plugin no file handles; the host does all downloading and writing.

#### Scenario: Valid text descriptor
- **WHEN** the host calls `getTextDownload('pg345', 'epub')` and the plugin returns one HTTPS file URL on its allowlist with `sizeBytes` and `format: 'epub'`
- **THEN** the host accepts the descriptor for hand-off to the download pipeline

#### Scenario: Descriptor with a content key is rejected
- **WHEN** a text descriptor includes `contentKey`
- **THEN** the host rejects it with `plugin-fault` reason `invalid-descriptor` and stores no key

#### Scenario: Text file URL outside the allowlist
- **WHEN** the descriptor's file URL is on a domain the plugin did not declare
- **THEN** the host rejects it with `plugin-fault` reason `invalid-descriptor`

#### Scenario: Unknown or mismatched format is rejected
- **WHEN** the descriptor's `format` is `pdf`, or is `txt` although `epub` was requested
- **THEN** the host rejects it with `plugin-fault` reason `invalid-descriptor`

#### Scenario: Oversize file is rejected
- **WHEN** the descriptor declares `sizeBytes` above 100 MB
- **THEN** the host rejects it with `plugin-fault` reason `invalid-descriptor` and downloads nothing

#### Scenario: More than one file is rejected
- **WHEN** the descriptor lists two files
- **THEN** the host rejects it with `plugin-fault` reason `invalid-descriptor`

#### Scenario: Format not offered
- **WHEN** the host requests a format the text does not have
- **THEN** the plugin rejects with `not-entitled` reason `not-found` and the host shows "This format is not available"

#### Scenario: Expired link refreshed
- **WHEN** the descriptor's `expiresAt` is within 60 seconds of the download starting
- **THEN** the host calls `getTextDownload` again for a fresh descriptor before transferring

### Requirement: Texts are subject to the common limits
Text entry points SHALL run under the same sandbox limits, error taxonomy, rate-limit back-off and capability gating as every other entry point. A plugin throwing `rate-limited` from `searchTexts` SHALL not be called for that entry point until the delay has passed, and offline calls SHALL fail with `network` reason `offline` without being delivered to the plugin when the host knows the device is offline.

#### Scenario: Rate limit on text search
- **WHEN** `searchTexts` throws `rate-limited` with `retryAfterSeconds: 30`
- **THEN** the host does not call `searchTexts` on that plugin again for 30 seconds while `getTextDownload` remains callable

#### Scenario: Hostile text plugin
- **WHEN** a plugin's `searchTexts` loops forever, returns a 3 MB result, or returns 10,000 items
- **THEN** the call is cut off or truncated under the sandbox and output limits, the plugin's other entry points stay unaffected, and the failure is reported as `plugin-fault`

#### Scenario: Offline text search
- **WHEN** the device is offline and the user searches for texts
- **THEN** the host reports `network` reason `offline` for that plugin without a plugin call

### Requirement: Error taxonomy
Plugins SHALL signal failure by throwing `host.PluginError(code, message, { reason?, retryAfterSeconds? })` with `code` one of `auth-required`, `not-entitled`, `rate-limited`, `network` or `plugin-fault`. Any other thrown value, unknown code, or host-detected violation SHALL be reported as `plugin-fault`. Each code SHALL map to a distinct host behaviour and user message.

#### Scenario: Rate limit honoured
- **WHEN** a plugin throws `rate-limited` with `retryAfterSeconds: 60`
- **THEN** the host does not call that plugin's same entry point again for 60 seconds and shows "Try again in a minute"

#### Scenario: Auth required prompts sign-in
- **WHEN** a plugin throws `auth-required`
- **THEN** the host shows the plugin's account as needing sign-in and offers "Sign in"

#### Scenario: Unknown error normalised
- **WHEN** a plugin throws the string `"oops"`
- **THEN** the host reports `plugin-fault` reason `exception`

#### Scenario: Plugin message is not trusted as markup
- **WHEN** a plugin error message contains HTML or a URL
- **THEN** the host displays it as plain text, truncated to 200 characters, attributed to the plugin
