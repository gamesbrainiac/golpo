# Spec Delta

## Purpose

Defines the reference "Audible-style" plugin that talks to the mock store, proving that the plugin API supports sign-in, credits, host-confirmed credit acquisition and protected downloads with key delivery, without any real store integration or DRM circumvention.

## ADDED Requirements

### Requirement: Package, permissions and distribution
The plugin SHALL have id `org.golpo.mockstore`, declare capabilities `search`, `source` and `account`, network permission and sign-in domain `mock-store.golpo.test` only, and `secureStorage: true`. It SHALL NOT be included in release builds. In open-flavour development builds and CI it SHALL be installable by link from the mock store's package endpoint, signed with a development publisher key and therefore unverified.

#### Scenario: Manifest validates
- **WHEN** the package is validated by the app and the SDK
- **THEN** both accept it with capabilities search, source and account and secure storage declared

#### Scenario: Not in release builds
- **WHEN** a release build lists bundled plugins
- **THEN** the mock store plugin is absent

#### Scenario: Installed by link from the mock store
- **WHEN** an open-flavour development build installs the plugin from the mock store's package link
- **THEN** the consent sheet shows the domain, the sign-in domain, secure storage access, the unverified trust level and the strong account warning, and installation succeeds after the risk tick

### Requirement: Sign in through the host
`signIn` SHALL start the store's authorization code flow with a fresh PKCE verifier and `host.auth.callbackUrl` as the redirect address through `host.auth.openSignIn`, SHALL exchange the returned code for tokens, and SHALL store them only in `host.secureStorage`. The plugin SHALL never see the username or password. A `state` that does not match the one sent SHALL fail the sign-in (no retry), and a failed sign-in SHALL store nothing. The host's error reasons are not extended: only `cancelled` is set, on `auth-required`; any other failure is `auth-required` without a reason, except a 429 or 5xx answer to the code exchange, which maps as in the error-mapping requirement.

#### Scenario: Successful sign-in
- **WHEN** the user completes the store's sign-in page
- **THEN** the plugin stores access and refresh tokens in secure storage and `getAccount` reports `signedIn: true`

#### Scenario: User cancels
- **WHEN** the user closes the sign-in sheet
- **THEN** `signIn` rejects with `auth-required` reason `cancelled` and nothing is stored

#### Scenario: Unverified warning before the store page
- **WHEN** the installed, unverified plugin starts a sign-in
- **THEN** the host's warning naming `mock-store.golpo.test` is shown before the store's sign-in page loads

#### Scenario: Code exchange rejected
- **WHEN** the token endpoint answers `invalid_grant`
- **THEN** `signIn` rejects with `auth-required` (the detail is in its message, which holds no code, verifier, state or token) and nothing is stored

### Requirement: Token refresh
The plugin SHALL refresh the access token transparently when it is expired or answered with `invalid_token`, using a single refresh at a time per call burst, SHALL store the rotated refresh token before using the new access token, and SHALL retry the original request once. A failed refresh SHALL reject with `auth-required`.

#### Scenario: Expired access token refreshed
- **WHEN** `getAccount` is called after the access token expired
- **THEN** the plugin refreshes, stores the new tokens and returns the account without the host seeing an error

#### Scenario: Refresh token revoked
- **WHEN** the refresh answers `invalid_grant`
- **THEN** the plugin clears its tokens and rejects with `auth-required` and the host shows "Sign in again"

#### Scenario: Concurrent calls refresh once
- **WHEN** two entry-point calls find the token expired at the same time
- **THEN** only one refresh request is sent and both calls succeed

### Requirement: Account summary
`getAccount` SHALL return `signedIn`, `displayName`, `creditBalance` and `ownedCount` from the store, and SHALL return `{ signedIn: false }` without a network call when no tokens are stored.

#### Scenario: Signed-in summary
- **WHEN** the seeded user with 3 credits and 2 owned titles is signed in
- **THEN** `getAccount` returns that name, `creditBalance: 3` and `ownedCount: 2`

#### Scenario: Signed out
- **WHEN** no tokens are stored
- **THEN** `getAccount` resolves `{ signedIn: false }` and sends no request

### Requirement: Search with availability
`search` SHALL query the catalogue for the configured marketplace and return items whose `availability` is `owned` when the account owns the title, `{ credits: 1 }` when it is credit-eligible and not owned, and the item is otherwise not available to this account and is omitted. Prices SHALL never be returned. Search SHALL work when signed out, returning no `owned` availability.

#### Scenario: Mixed availability
- **WHEN** a signed-in user searches and one result is owned, one is credit-eligible and one is not credit-eligible
- **THEN** the owned and credit-eligible items show `owned` and `{ credits: 1 }` and the other is omitted

#### Scenario: Signed-out search
- **WHEN** no account is signed in
- **THEN** search still returns results with credit availability and no price

#### Scenario: Marketplace respected
- **WHEN** the marketplace setting is `uk`
- **THEN** the results come from the UK marketplace catalogue and contain no prices

### Requirement: Details and acquire methods
`getDetails` SHALL return the search fields plus description, chapters, series where present, the store's unauthenticated `sampleUrl`, the total `sizeBytes` of the selected quality, and `acquireMethods` listing `credit` only when the title is credit-eligible and the account has at least one credit, and an empty list when owned. An unknown title SHALL reject with `not-entitled` reason `not-found`.

#### Scenario: Credit offered
- **WHEN** a signed-in user with credits views a credit-eligible title
- **THEN** `acquireMethods` is `['credit']` and no price is returned

#### Scenario: Sample and size in details
- **WHEN** the host requests details of a catalogue title
- **THEN** they include a `sampleUrl` on `mock-store.golpo.test` and the total `sizeBytes`

#### Scenario: No credits left
- **WHEN** the account has 0 credits
- **THEN** `acquireMethods` is empty and no price or purchase route is offered

#### Scenario: Already owned
- **WHEN** the title is owned
- **THEN** `acquireMethods` is empty and availability is `owned`

### Requirement: Acquire honours the host confirmation
`acquire(id, method, { confirmationToken })` SHALL be performed only with the confirmation token the host supplies, SHALL send that token as the acquisition idempotency key, and SHALL resolve `{ status: 'owned' }` on success. It SHALL reject any method other than `credit`, and a call without a usable confirmation token, with `not-entitled` and the detail in the message, sending no request. It SHALL never call the purchase endpoint from any other entry point. (Owner decision of 2026-12-15: a plugin sets no reason other than `cancelled` and `not-found` and never throws `plugin-fault`; insufficient credits and a missing confirmation are `not-entitled` with the detail in the message.)

#### Scenario: Buy with a credit
- **WHEN** the host calls `acquire('B001', 'credit', { confirmationToken })` with a fresh token
- **THEN** one acquisition request is sent with that token as idempotency key and the result is `owned`

#### Scenario: Insufficient credits
- **WHEN** the store answers `insufficient-credits`
- **THEN** the plugin rejects with `not-entitled` with insufficient credits in its message and no title becomes owned

#### Scenario: Non-credit method
- **WHEN** `acquire('B001', 'money')` is invoked
- **THEN** the plugin rejects with `not-entitled` and sends no purchase request

#### Scenario: Missing token
- **WHEN** `acquire` is invoked without a confirmation token
- **THEN** the plugin rejects with `not-entitled` and sends no purchase request

#### Scenario: Retry with a new token after network failure
- **WHEN** an acquisition fails with a network error and the host retries with a new token
- **THEN** the plugin first checks the library and returns `owned` without a second charge if the earlier request had succeeded

### Requirement: Protected download descriptor
`getDownload` SHALL, for an owned title, request the licence and return a descriptor with one file per chapter (HTTPS URL, `sizeBytes`, `sha256` of the ciphertext, `mimeType`), `chapters`, `contentKey` of scheme `aes-256-ctr` with the key and per-file IVs (`perFile: true`), and `expiresAt` from the licence. The plugin SHALL never download or decrypt file bytes.

#### Scenario: Owned title descriptor
- **WHEN** the host requests the download of an owned title
- **THEN** the descriptor carries the files, digests, chapters, key, IVs and expiry

#### Scenario: Not owned
- **WHEN** the store answers `not-entitled`
- **THEN** the plugin rejects with `not-entitled` and the host offers acquisition

#### Scenario: Key absent from logs
- **WHEN** a descriptor is produced
- **THEN** no plugin log entry contains the key or IV values

### Requirement: Expired download URLs
When the host asks again for a descriptor after `expiresAt`, the plugin SHALL fetch a fresh licence and return new URLs with the same key. The plugin SHALL NOT cache descriptors beyond their expiry.

#### Scenario: Fresh URLs on resume
- **WHEN** the host requests a descriptor for a title whose earlier URLs expired
- **THEN** it receives new URLs, the same key and a later `expiresAt`

### Requirement: Sign-out wipes secrets
`signOut` SHALL revoke the refresh token at the store when reachable, remove all tokens from secure storage, and clear any cached account data, resolving even if the store cannot be reached.

#### Scenario: Sign out online
- **WHEN** the user signs out
- **THEN** the store receives a revoke request and secure storage holds no tokens afterwards

#### Scenario: Sign out offline
- **WHEN** the device is offline
- **THEN** local tokens are still removed and `signOut` resolves

#### Scenario: Revoked tokens are unusable
- **WHEN** a revoked refresh token is presented to the store after sign-out
- **THEN** the store answers `invalid_grant`

### Requirement: Error mapping to host codes
The plugin SHALL map store responses to the host taxonomy: 401 after a failed refresh to `auth-required`; 403 `not-entitled` and 404 to `not-entitled`; 402 to `not-entitled` (the code, no reason, the detail in the message); 429 to `rate-limited` with `retryAfterSeconds` from `Retry-After` (whole seconds, at most 3600; absent when the header is missing or is not a plain number of seconds), on every entry point, in the token refresh and in the sign-in code exchange; 5xx and transport failures to `network` (no reason of the plugin's own, the detail in the message only; the host reports transport reasons such as `timeout` and `offline`); malformed responses to `network` (detail in the message only; a plugin never throws `plugin-fault`).

#### Scenario: Rate limited
- **WHEN** fault injection makes the store answer 429 with `Retry-After: 30`
- **THEN** the plugin rejects with `rate-limited` and `retryAfterSeconds: 30`

#### Scenario: Server unavailable
- **WHEN** the store answers 503
- **THEN** the plugin rejects with `network` and no reason, the detail in its message

#### Scenario: Slow store
- **WHEN** fault injection delays responses beyond the host's fetch timeout
- **THEN** the plugin rejects with `network` reason `timeout`

#### Scenario: Offline
- **WHEN** the device is offline
- **THEN** the plugin rejects with `network` reason `offline`

### Requirement: Per-plugin settings
The manifest SHALL declare settings `marketplace` (enum `us`, `uk`, `de`, default `us`) and `quality` (enum `standard`, `high`, default `high`), shown on the plugin's settings screen, and both SHALL change requests to the store. It SHALL NOT declare a Wi-Fi setting (the host's per-plugin network setting covers that) or any setting that affects spend confirmation.

#### Scenario: Quality changes the licence request
- **WHEN** `quality` is `standard` and a descriptor is requested
- **THEN** the licence request asks for the standard rendition and the files are the standard ones

#### Scenario: Defaults
- **WHEN** the user has changed nothing
- **THEN** the plugin uses marketplace `us` and quality `high`, and its settings screen lists no Wi-Fi option

#### Scenario: No confirmation setting exists
- **WHEN** the user opens the plugin's settings and taps Get with a credit
- **THEN** no credit-confirmation option is listed and the host shows its spend confirmation before `acquire` is called

#### Scenario: Settings screen is accessible
- **WHEN** a screen reader user opens the plugin's settings
- **THEN** each setting row has a label and current value, controls are at least 44 pt, and the screen scales to 200% text

### Requirement: Full journey against the mock store
The end-to-end run on the developer machine SHALL start the mock store as plain Node and run the full journey on an iOS simulator (`make e2e-ios`) and on Android (`make e2e-android`): install by link, accept the unverified warnings, sign in, search, buy with a credit, download, decrypt, library and play. It SHALL NOT run on a hosted service. The fault scenarios SHALL run on both targets.

#### Scenario: Happy path
- **WHEN** the job runs the journey with the seeded user
- **THEN** the credit balance drops by 1, the decrypted book appears in the library with its chapters and playback starts

#### Scenario: Corrupt file
- **WHEN** the corrupt-file fault is enabled before the download
- **THEN** the download is rejected on digest mismatch, no book is added to the library and the user sees a retry option

#### Scenario: Insufficient credits in the app
- **WHEN** the seeded user with no credits taps Get on a credit title
- **THEN** the app offers an explanation and no title is added

#### Scenario: Journey stops when the store is unhealthy
- **WHEN** the mock store fails its health check
- **THEN** the job fails with the service log attached and does not run the journey
