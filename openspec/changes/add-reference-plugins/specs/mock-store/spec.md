# Spec Delta

## Purpose

Defines the mock store in `tools/mock-store/`: a small service we own that imitates a commercial audiobook store (accounts, credits, purchases, entitlements, encrypted downloads with a licence endpoint, fault injection) so the plugin API and the app can be tested end to end, run only with podman and implementing our own scheme, not any third party's DRM.

## ADDED Requirements

### Requirement: Runs with podman only
The mock store SHALL be built from a `Containerfile` and started with `podman run` or `podman kube play` from a kube YAML file, with documented `make` targets for both, for local runs. CI runs no podman: CircleCI jobs on the Linux container executor and the macOS executor run it as plain Node (`make mock-store-node`). No docker command, `Dockerfile`, or docker-only feature SHALL be used. It SHALL become healthy within 10 seconds of start.

#### Scenario: Start with podman
- **WHEN** a developer runs the documented podman command
- **THEN** the health endpoint answers within 10 seconds and the seeded catalogue can be queried

#### Scenario: Start from kube YAML
- **WHEN** the developer runs `podman kube play` with the provided YAML
- **THEN** the same service starts with the same ports and seed data

#### Scenario: Plain Node on the macOS runner
- **WHEN** an end-to-end job runs `make mock-store-node` on CircleCI
- **THEN** the same service starts from the same sources and seed data without podman and answers its health endpoint within 10 seconds

#### Scenario: Docker is not used
- **WHEN** the repository guardrail scans the mock store, its scripts and the CI configuration
- **THEN** it fails if it finds a docker command or a `Dockerfile`

### Requirement: States that it implements its own scheme
The mock store SHALL state, in its README, on its `/about` endpoint and in a response header on licence responses, that it implements Golpo's own test scheme (standard AES with keys delivered by a licence endpoint), that it is not Audible or any other store, and that it implements no third party's DRM and cannot be used to decrypt any third-party content.

#### Scenario: About endpoint
- **WHEN** a client requests `/about`
- **THEN** the response names the service as a Golpo test fixture and includes the no-third-party-DRM statement

#### Scenario: Licence response header
- **WHEN** a licence response is returned
- **THEN** it carries a header identifying the scheme as `golpo-mock-aes` and the test-only notice

### Requirement: Seeded public-domain catalogue
The mock store SHALL start with a deterministic catalogue of at least 12 public-domain titles with ids, authors, narrators, durations, descriptions, covers, per-marketplace availability (`us`, `uk`, `de`), a credit-eligible flag, and small generated audio files per chapter in `standard` and `high` quality renditions. Search SHALL match title and author, support paging, and honour the marketplace parameter. Each title SHALL offer an unauthenticated sample clip.

#### Scenario: Search
- **WHEN** a client searches the catalogue for `dracula` in marketplace `us`
- **THEN** the matching titles are returned for the US marketplace with a credit-eligible flag and no prices

#### Scenario: Unknown marketplace
- **WHEN** a client searches with marketplace `xx`
- **THEN** the store answers 400 with an error code `unknown-marketplace`

#### Scenario: Sample without sign-in
- **WHEN** an unauthenticated client requests a title's sample clip
- **THEN** it receives an unencrypted audio clip of at most 60 seconds

### Requirement: Browser sign-in with authorization code and PKCE
The mock store SHALL provide an OAuth-style authorization page where a user signs in with seeded credentials and which redirects to the requested `redirect_uri` with a one-time `code`, and a token endpoint that exchanges the code plus PKCE verifier for tokens. Codes SHALL expire after 60 seconds and work once. Only the registered redirect addresses SHALL be accepted: `golpo-plugin://callback/org.golpo.mockstore` and `golpo-open-plugin://callback/org.golpo.mockstore`.

#### Scenario: Successful sign-in
- **WHEN** a user signs in with valid seeded credentials and approves
- **THEN** the browser is redirected to the callback with a `code` that exchanges for an access and a refresh token

#### Scenario: Unregistered redirect address
- **WHEN** an authorization request names the redirect address `golpo-plugin://callback/org.example.other`
- **THEN** the page shows an error and issues no code

#### Scenario: Wrong password
- **WHEN** the user submits a wrong password
- **THEN** the page shows an error and issues no code

#### Scenario: Replayed or wrong-verifier code
- **WHEN** a code is exchanged twice or with a wrong PKCE verifier
- **THEN** the token endpoint answers `invalid_grant`

#### Scenario: Sign-in page is accessible
- **WHEN** a screen reader user opens the authorization page
- **THEN** fields have labels, the submit button is at least 44 pt, and text scales to 200% without clipping

### Requirement: Token lifetime, refresh and revocation
Access tokens SHALL expire after a configurable lifetime (default 15 minutes). The refresh grant SHALL return a new access token and rotate the refresh token, rejecting reuse of a rotated token by revoking the family. A revoke endpoint SHALL invalidate a token. Protected endpoints SHALL answer 401 with `invalid_token` for missing, expired or revoked tokens.

#### Scenario: Refresh rotates
- **WHEN** a client refreshes with a valid refresh token
- **THEN** it receives a new access token and a new refresh token and the old refresh token stops working

#### Scenario: Refresh token reuse
- **WHEN** a rotated refresh token is presented again
- **THEN** the store answers `invalid_grant` and revokes all tokens in that family

#### Scenario: Expired access token
- **WHEN** a client calls a protected endpoint with an expired access token
- **THEN** the store answers 401 with `invalid_token`

### Requirement: Credits and purchase
Each account SHALL have an integer credit balance and no money balance. `POST /v1/purchases` SHALL acquire a title with `method` `credit` only (cost 1 credit, only for credit-eligible titles), reject any other method with 400 `unsupported-method`, require an idempotency key, deduct the balance atomically and return the purchase. Repeating a key SHALL return the original purchase without charging again.

#### Scenario: Buy with a credit
- **WHEN** an account with 3 credits buys a credit-eligible title with method `credit`
- **THEN** the balance becomes 2 and the title is owned

#### Scenario: Insufficient credits
- **WHEN** an account with 0 credits buys with method `credit`
- **THEN** the store answers 402 with `insufficient-credits`, nothing is deducted and the title is not owned

#### Scenario: Money method rejected
- **WHEN** a client buys a title with method `money`
- **THEN** the store answers 400 with `unsupported-method`, nothing is deducted and the title is not owned

#### Scenario: Idempotent retry
- **WHEN** the same idempotency key is sent twice
- **THEN** the second response returns the first purchase and the balance is deducted once

#### Scenario: Already owned
- **WHEN** an account buys a title it already owns
- **THEN** the store answers 409 with `already-owned` and charges nothing

### Requirement: Owned library and entitlement checks
`GET /v1/account` SHALL return display name, credit balance and owned count. `GET /v1/library` SHALL list owned titles with purchase dates. Licence and download endpoints SHALL answer 403 `not-entitled` for titles the account does not own, and one account SHALL never see another account's library.

#### Scenario: Library lists purchases
- **WHEN** an account has bought two titles
- **THEN** the library lists exactly those two and the account owned count is 2

#### Scenario: Not entitled
- **WHEN** an account requests the licence for a title it has not bought
- **THEN** the store answers 403 with `not-entitled`

#### Scenario: Accounts are isolated
- **WHEN** account B requests account A's purchase by id
- **THEN** the store answers 404

### Requirement: Encrypted downloads with expiring URLs
For an owned title the store SHALL provide per-chapter audio files encrypted with AES-256-CTR under a key unique to that purchase, with a per-file IV, served over signed URLs that expire (default 10 minutes), support HTTP range requests, and carry SHA-256 digests and sizes of the ciphertext. Expired or tampered URLs SHALL answer 403.

#### Scenario: Download and decrypt
- **WHEN** a client downloads a file with its signed URL and decrypts it with the purchase key and IV
- **THEN** the result is the original audio and matches the catalogue's chapter

#### Scenario: Ciphertext differs per purchase
- **WHEN** two accounts buy the same title
- **THEN** their encrypted files differ and each key decrypts only its own

#### Scenario: Expired URL
- **WHEN** a client uses a download URL after it expired
- **THEN** the store answers 403 with `url-expired`

#### Scenario: Range request
- **WHEN** a client requests bytes from the middle of an encrypted file
- **THEN** the store answers 206 with exactly that range

### Requirement: Licence endpoint delivers the content key
`GET /v1/titles/{id}/licence` SHALL, for an entitled account with a valid token, return the scheme `aes-256-ctr`, the base64 key, per-file IVs, the file list with fresh signed URLs, sizes, digests and the URL expiry time. Keys SHALL NOT appear in any other response, URL, header or log.

#### Scenario: Licence for an owned title
- **WHEN** an entitled client requests the licence
- **THEN** it receives the key, per-file IVs, file URLs, sizes, digests and expiry

#### Scenario: Refreshing expired URLs
- **WHEN** a client requests the licence again after URLs expired
- **THEN** it receives fresh URLs for the same key and IVs

#### Scenario: Key never logged
- **WHEN** the service's logs are inspected after licence requests
- **THEN** no log line contains key material

### Requirement: Fault injection and reset
An admin interface protected by a control token SHALL let tests, per account or globally, switch on: an immediately expired access token, 429 with `Retry-After`, slow responses with a configured delay, a corrupted download file (wrong bytes with a correct digest header), and forced insufficient credits. It SHALL provide a reset that restores seed data and clears all faults. The admin interface SHALL be unreachable without the control token.

#### Scenario: Inject a rate limit
- **WHEN** a test enables 429 with `Retry-After: 30` for an account
- **THEN** that account's API calls answer 429 with that header until the fault is cleared

#### Scenario: Corrupt file
- **WHEN** the corrupt-file fault is enabled and a client downloads the file
- **THEN** the bytes do not match the digest delivered by the licence

#### Scenario: Reset restores seed data
- **WHEN** a test calls reset after purchases and faults
- **THEN** balances, ownership and faults return to the seed state

#### Scenario: Admin needs the token
- **WHEN** a client calls the admin interface without the control token
- **THEN** the store answers 401

### Requirement: Plugin package endpoint
The mock store SHALL serve the signed reference plugin package at `/plugins/org.golpo.mockstore.golpo` and its unpacked form under `/plugins/org.golpo.mockstore/`, so that open-flavour development builds install it by link like any third-party plugin. There is no registry in v1.

#### Scenario: Package served for a link install
- **WHEN** an open-flavour development build installs from `https://mock-store.golpo.test/plugins/org.golpo.mockstore.golpo`
- **THEN** the package downloads, its hash and development signature verify, and the consent screen shows it as unverified

#### Scenario: Unpacked form served
- **WHEN** a development build installs from `https://mock-store.golpo.test/plugins/org.golpo.mockstore/manifest.json`
- **THEN** the bundle and signature beside it are found and the consent screen is shown

### Requirement: TLS and reachable development address
The mock store SHALL serve HTTPS under `mock-store.golpo.test` with a certificate from a repository-generated development CA. Development builds SHALL reach it from every host network path (plugin fetch, package fetcher, download engines, sign-in browser): the name resolves through the test environment (emulator DNS, CI hosts file), and the CA and the private-address exemption apply only with `GOLPO_DEV_HOSTS`, which release builds never set.

#### Scenario: Development build reaches the store
- **WHEN** a debug build with the development mapping calls the store host name
- **THEN** the request reaches the container over TLS validated against the development CA

#### Scenario: Download engine reaches the store
- **WHEN** a development build on the Android emulator downloads a licensed file from `mock-store.golpo.test`
- **THEN** the native download engine connects over TLS validated against the development CA

#### Scenario: Sign-in browser reaches the store
- **WHEN** a development build opens the mock store's sign-in page on the emulator or simulator
- **THEN** the page loads over TLS without a certificate warning

#### Scenario: Release build cannot reach it
- **WHEN** a release build's plugin fetches the mock store host name in the same environment
- **THEN** the host refuses the connection, either with `address-not-allowed` or as an untrusted certificate
