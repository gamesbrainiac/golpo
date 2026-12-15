# Mock store fixtures

Recorded HTTP answers of the mock store service (`tools/mock-store/`) to the requests the reference plugin
`org.golpo.mockstore` makes. The offline tests replay them through the SDK's mock `host.fetch`
(`loadFixtureDir`, fixture format 1: `{ format, fixtures: [{ request, response | failure }] }`). Nothing here
touches the network.

Re-record with `node scripts/record-fixtures.mjs` (from `plugins/org.golpo.mockstore/`; add `--out DIR` to write
elsewhere). The script starts the service in-process on 127.0.0.1 over HTTPS with a generated development
certificate, runs every case below, and writes the ten files. It contacts nothing else. Two runs write
byte-identical files; `packages/plugin_sdk/test/reference-mock-store.test.ts` checks that against the committed
files.

## Contract assumed by the fixtures

Request URLs are `https://mock-store.golpo.test` plus the path and query below. Matching ignores query order.
A fixture lists only the headers it pins: `authorization` (the session's bearer token) and `idempotency-key`
(the host's confirmation token). Form bodies must match field for field, so a plugin that sends extra fields
fails to match. The plugin must send exactly these shapes:

| Purpose | Request | Notes |
| --- | --- | --- |
| Code exchange | `POST /oauth/token` form `grant_type=authorization_code`, `code`, `code_verifier` (any value), `redirect_uri=golpo-plugin://callback/org.golpo.mockstore`, `client_id=org.golpo.mockstore` | |
| Refresh | `POST /oauth/token` form `grant_type=refresh_token`, `refresh_token`, `client_id` | |
| Sign out | `POST /oauth/revoke` form `token`, `client_id` | |
| Account | `GET /v1/account` with bearer | |
| Library | `GET /v1/library` with bearer (the listing, for search and details) | |
| Ownership | `GET /v1/library/<id>` with bearer | acquire's check before a purchase: 200 owned, 403 not owned, 404 unknown title |
| Search | `GET /v1/titles?marketplace=<m>`, `&q=<text>` only when the text is not empty | `limit` is not sent (default 20) |
| Details | `GET /v1/titles/<id>?marketplace=<m>` | |
| Purchase | `POST /v1/purchases`, header `idempotency-key`, JSON `{titleId, method:"credit"}` | |
| Licence | `GET /v1/titles/<id>/licence?quality=<standard\|high>` with bearer | |

## Redaction and normalisation

- Every access token, refresh token and authorization code the service issued is replaced by its session's
  placeholder, the same in requests and responses: `access-<s>`, `refresh-<s>`, `code-<s>`. After one refresh
  the new pair is `access-<s>-2` and `refresh-<s>-2` (the session name is the scenario's, as in
  `tools/test/support/mock-store-plugin.js`, `sessionOf`).
- The `code_verifier` of an exchange is `[REDACTED]` (the plugin draws its own).
- The licence `key` is the fixed fake `ERERERERERERERERERERERERERERERERERERERERERE=` (32 bytes of 0x11).
  The keys and IVs in licence.json belong to the mock store's seed data and are test-only by construction: they protect only the store's generated sample audio.
- Every URL signature (`sig=`) is the fixed fake `FAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAK` (43 characters).
- The host is `mock-store.golpo.test` (the service's port is dropped).
- Kept real: sizes, digests, IVs, `expires` values, purchase ids and times. Times are real values of the
  recording clock, which starts at the contract clock start 2026-01-01T00:00:00Z: sign-in, purchase and the first
  licence are at that instant (licence `expiresAt` 2026-01-01T00:10:00.000Z), and the second licence of the
  resume case is at 00:10:01 (`expiresAt` 00:20:01), as that scenario moves the clock by a second past the first
  expiry.
- Kept from responses: an allowlist of headers (`cache-control`, `content-type`, `idempotent-replayed`, `pragma`,
  `referrer-policy`, `retry-after`, `www-authenticate`, `x-content-type-options`, `x-golpo-notice`,
  `x-golpo-scheme`). Cookies, `Set-Cookie`, server banners and transfer headers are never written. The seed
  password is typed into the sign-in page only; no saved request carries it.
- The recorder checks that no real token, code or key remains in any file before writing it.

## Reproducibility

The service runs with a fixed content secret and control token. The recorder replaces node's `randomBytes` and
`randomUUID` for its own process with a seeded source, so tokens, codes and purchase ids are the same on every
run, and the clock is injected. Cases run in a fixed order and reset the service before each one.

## Files

`recorded` means the service answered the request as it is written. `synthetic` means hand-written in
the recorder, because the service cannot produce that answer or no real condition produces it. Every
synthetic entry is listed below.

| File | Entry (request) | Session (seed user) | Recorded or synthetic | Serves |
| --- | --- | --- | --- | --- |
| sign-in.json | `POST /oauth/token` authorization_code, `code-signin` | `signin` (reader) | recorded | Successful sign-in |
| sign-in.json | same, `code-unverified` | `unverified` (reader) | recorded | Unverified warning before the store page |
| sign-in.json | same, `code-exchange-rejected` (a code never issued) | `exchange-rejected` | recorded, 400 `invalid_grant` | Code exchange rejected |
| sign-in.json | same for each other session below (`code-<s>`) | refresh-ok, refresh-revoked, refresh-burst, summary (other), mixed, credit-offered, no-credits (empty), already-owned, buy, insufficient, retry, download, not-owned, key-logs, resume, quality, defaults, signout, signout-offline, signout-revoked, rate-limited, unavailable, slow, offline | recorded | the sign-in of each scenario |
| refresh.json | `GET /v1/account`, `Bearer access-refresh-ok`, 401 `invalid_token` | refresh-ok | recorded (the expired-token fault, one triggering) | Expired access token refreshed |
| refresh.json | `POST /oauth/token` refresh, `refresh-refresh-ok` | refresh-ok | recorded, 200 new pair `-2` | Expired access token refreshed |
| account.json | `GET /v1/account`, `Bearer access-refresh-ok-2` | refresh-ok | recorded | Expired access token refreshed |
| refresh.json | `GET /v1/account`, `Bearer access-refresh-revoked`, 401 | refresh-revoked (family revoked by a set-up call, not saved) | recorded | Refresh token revoked |
| refresh.json | refresh `refresh-refresh-revoked`, 400 `invalid_grant` | refresh-revoked | recorded | Refresh token revoked |
| details.json | `GET /v1/titles/moby-dick?marketplace=us` | none (public) | recorded | Concurrent calls refresh once; Credit offered |
| refresh.json | `GET /v1/account` and `GET /v1/library`, `Bearer access-refresh-burst`, 401 each (two faults) | refresh-burst | recorded | Concurrent calls refresh once |
| refresh.json | refresh `refresh-refresh-burst`, 200 | refresh-burst | recorded | Concurrent calls refresh once |
| account.json | `GET /v1/account`, `Bearer access-refresh-burst-2` | refresh-burst | recorded | Concurrent calls refresh once |
| library.json | `GET /v1/library`, `Bearer access-refresh-burst-2` | refresh-burst | recorded | Concurrent calls refresh once |
| account.json | `GET /v1/account`, `Bearer access-summary`, 200 `{displayName: "Other Seed", credits: 3, ownedCount: 2}` | summary (other, which the service gives 3 credits and no titles) | **synthetic**: the service cannot hold 3 credits with 2 owned titles | Signed-in summary |
| library.json | `GET /v1/library`, `Bearer access-mixed` (lists dracula, bought by a set-up call) | mixed (reader) | recorded | Mixed availability |
| search.json | `GET /v1/titles?marketplace=us` | none | recorded | Mixed availability; Signed-out search; Defaults |
| search.json | `GET /v1/titles?marketplace=us&q=dracula` | none | recorded (a query with results) | search probes |
| search.json | `GET /v1/titles?marketplace=us&q=zzz-no-such-title` | none | recorded (no results) | search probes |
| search.json | `GET /v1/titles?marketplace=uk` | none | recorded | Marketplace respected |
| details.json | `GET /v1/titles/dracula?marketplace=us` | none (public) | recorded | Sample and size in details; Already owned; descriptor set-ups |
| details.json | `GET /v1/titles/moby-dick?marketplace=uk`, 404 `title-not-available` | none | recorded | title unavailable in the marketplace |
| account.json | `GET /v1/account`, `Bearer access-credit-offered` | credit-offered (reader) | recorded | Credit offered |
| library.json | `GET /v1/library`, `Bearer access-credit-offered` (empty) | credit-offered | recorded | Credit offered |
| account.json | `GET /v1/account`, `Bearer access-no-credits` (0 credits) | no-credits (empty) | recorded | No credits left |
| library.json | `GET /v1/library`, `Bearer access-no-credits` (empty) | no-credits | recorded | No credits left |
| purchase.json | `POST /v1/purchases`, key `CONFIRM(8)` for dracula, 409 `already-owned` | already-owned (reader, dracula bought by a set-up call) | recorded | Already owned |
| library.json | `GET /v1/library/dracula`, `Bearer access-already-owned`, 200 | already-owned | recorded | acquire of an owned title (no purchase) |
| account.json | `GET /v1/account`, `Bearer access-already-owned` | already-owned | recorded | Already owned |
| library.json | `GET /v1/library`, `Bearer access-already-owned` (dracula) | already-owned | recorded | Already owned |
| library.json | `GET /v1/library/moby-dick` 403, `/a-christmas-carol` 403, `/no-such-title` 404, `Bearer access-buy`, before the purchase | buy | recorded | acquire's ownership check |
| purchase.json | `POST /v1/purchases` moby-dick, key `CONFIRM(1)` (T1), 201 | buy (reader) | recorded | Buy with a credit |
| library.json | `GET /v1/library/moby-dick`, `Bearer access-buy`, 200 after the purchase | buy | recorded | a new token for the now owned title |
| purchase.json | same request again, 201 with `idempotent-replayed: true` | buy | recorded | idempotent replay |
| purchase.json | `POST /v1/purchases` a-christmas-carol, key `CONFIRM(7)`, 422 `not-credit-eligible` | buy | recorded | not credit-eligible |
| library.json | `GET /v1/library/moby-dick`, `Bearer access-insufficient`, 403 | insufficient | recorded | acquire's ownership check |
| purchase.json | `POST /v1/purchases` moby-dick, key `CONFIRM(2)`, 402 `insufficient-credits` | insufficient (reader, insufficient-credit fault, one triggering) | recorded | Insufficient credits |
| library.json | `GET /v1/library/moby-dick`, `Bearer access-retry`, 403 before the purchase | retry | recorded | the first call's ownership check |
| purchase.json | `POST /v1/purchases` moby-dick, key `CONFIRM(3)`, failure `timeout` | retry (reader) | **synthetic**: the first request is answered by a simulated network failure, while the service really answers 201 (next entry) | Retry with a new token after network failure |
| purchase.json | same request, 201 (the purchase the service really made) | retry | recorded | Retry with a new token after network failure |
| library.json | `GET /v1/library/moby-dick`, `Bearer access-retry`, 200 (moby-dick owned) | retry | recorded | Retry with a new token after network failure |
| details.json | `GET /v1/titles/moby-dick?marketplace=us` | none | recorded | Not owned |
| licence.json | `GET /v1/titles/moby-dick/licence?quality=high`, `Bearer access-not-owned`, 403 `not-entitled` | not-owned (reader, nothing bought) | recorded | Not owned |
| licence.json | `GET /v1/titles/dracula/licence?quality=high`, `Bearer access-download` | download (reader, dracula bought by a set-up call) | recorded | Owned title descriptor |
| licence.json | same, `Bearer access-key-logs` | key-logs (reader) | recorded | Key absent from logs |
| licence.json | same, `Bearer access-resume`, first (licence expires 00:10:00) | resume (reader) | recorded | Fresh URLs on resume |
| licence.json | same, `Bearer access-resume`, second at 00:10:01 (expires 00:20:01); the plugin receives it after the first | resume | recorded | Fresh URLs on resume |
| licence.json | `GET /v1/titles/dracula/licence?quality=high`, `Bearer access-quality` | quality (reader) | recorded | Quality changes the licence request |
| licence.json | `GET /v1/titles/dracula/licence?quality=standard`, `Bearer access-quality` | quality | recorded | Quality changes the licence request |
| licence.json | `GET /v1/titles/dracula/licence?quality=high`, `Bearer access-defaults` | defaults (reader) | recorded | Defaults |
| signout.json | `POST /oauth/revoke` token `refresh-signout`, `client_id`, 200 | signout (reader) | recorded | Sign out online |
| signout.json | `POST /oauth/revoke` token `refresh-signout-offline`, failure `offline` | signout-offline (reader) | **synthetic**: the device is offline, so the service is never reached | Sign out offline |
| signout.json | `POST /oauth/revoke` token `refresh-signout-revoked`, 200 | signout-revoked (reader) | recorded | Revoked tokens are unusable |
| signout.json | `POST /oauth/token` refresh `refresh-signout-revoked`, 400 `invalid_grant` | signout-revoked | recorded | Revoked tokens are unusable |
| faults.json | `GET /v1/account`, `Bearer access-rate-limited`, 429 with `retry-after: 30` | rate-limited (reader, rate-limit fault, one triggering) | recorded | Rate limited |
| faults.json | `GET /v1/account`, `Bearer access-unavailable`, 503 `service-unavailable` | unavailable (reader) | **synthetic**: the service has no 503 fault | Server unavailable |
| faults.json | `GET /v1/account`, `Bearer access-slow`, failure `timeout` | slow (reader) | **synthetic**: a delayed answer cannot be replayed as a timeout | Slow store |
| faults.json | `GET /v1/account`, `Bearer access-offline`, failure `offline` | offline (reader) | **synthetic**: the device has no connection | Offline |

Scenarios with no request (the sign-in is cancelled, nothing is signed in, the manifest and settings checks, and
Missing token or the non-credit method, which the plugin must refuse before it sends anything) have no entries.
The set-up calls (sign-ins that are not needed, purchases that only make an owned title, the revoke that ends a
family before a refresh) are sent but not saved.
