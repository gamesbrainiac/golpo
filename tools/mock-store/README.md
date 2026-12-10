# Golpo mock store

A **Golpo test fixture** that imitates an audiobook store (catalogue, accounts, credits, purchases,
downloads) so the reference store plugin and the app can be tested end to end without a real store.

**Statement of scheme.** This service implements Golpo's own test scheme (standard AES-256-CTR with
content keys delivered by a licence endpoint, scheme name `golpo-mock-aes`). It is not Audible or any
other store. It implements no third-party DRM and cannot be used to decrypt any third-party content.
The same statement is served by `/about` (and, in a later task, a header on licence responses).

**Never deploy this service publicly.** It is a test double with seeded passwords and an unprotected
in-memory state. It binds to loopback (`127.0.0.1`) unless `MOCK_STORE_HOST` says otherwise.

Status: skeleton, catalogue, TLS and the sign-in page (tasks REF-402, REF-404, REF-405, REF-406). Tokens, purchases, library, downloads, licence,
faults, packages and the podman image arrive in tasks REF-403 onward (openspec change
`add-reference-plugins`, group 4).

## Run

Needs Node 22.18 or newer (it runs the TypeScript sources directly through Node's type stripping, so
there is no build step and no runtime dependency).

```sh
npm --prefix tools/mock-store ci
sh tools/mock-store/pki/gen.sh                                          # once: development CA and server certificate (see TLS below)
MOCK_STORE_CONTROL_TOKEN=dev-token node tools/mock-store/src/main.ts   # or: npm --prefix tools/mock-store start
npm --prefix tools/mock-store test        # vitest, in-process on ephemeral loopback ports
npm --prefix tools/mock-store run lint
npm --prefix tools/mock-store run typecheck
```

`make check` runs lint and typecheck (`tools/analyze.sh`) and the tests (`tools/test.sh`).

## Configuration (environment variables, all optional)

| Variable | Default | Meaning |
| --- | --- | --- |
| `MOCK_STORE_HOST` | `127.0.0.1` | Interface to bind. Set `0.0.0.0` only inside a container whose published port is loopback-only. |
| `MOCK_STORE_PORT` | `8443` | Port (`0` picks a free one). |
| `MOCK_STORE_SEED_DIR` | `seed/` next to this file | Directory with the seed JSON files. |
| `MOCK_STORE_CONTROL_TOKEN` | unset | Token for the admin interface. Unset means the admin interface answers 403 `admin-disabled`. |
| `MOCK_STORE_TLS_CERT` | `pki/server.pem` | Server certificate (PEM) the service presents. |
| `MOCK_STORE_TLS_KEY` | `pki/server.key` | Its private key (PEM). |
| `MOCK_STORE_INSECURE_HTTP` | unset | `1` serves plain HTTP instead of HTTPS (explicit opt-in for tests; cannot be combined with the two variables above). |
| `MOCK_STORE_MAX_BODY_BYTES` | `1048576` | Largest accepted request body (413 above it). |

## TLS and the development CA

The service serves **HTTPS only** (TLS 1.2 or newer, HTTP/1.1; no plain-HTTP listener beside it) with a
certificate issued by a repository-generated **development CA**. The app's plugin fetch stack only
speaks validated HTTPS, so development builds (and only those, task `add-reference-plugins` D9) trust
this CA for `mock-store.golpo.test`. Without a certificate the service refuses to start and says how to
create one. `createApp()` itself defaults to plain HTTP so in-process unit tests need no certificate;
`main` never does unless `MOCK_STORE_INSECURE_HTTP=1`.

```sh
sh tools/mock-store/pki/gen.sh          # writes ca.pem, ca.key, server.pem, server.key next to the script
sh tools/mock-store/pki/gen.sh --out D  # elsewhere (the tests use a temp directory)
sh tools/mock-store/pki/gen.sh --force  # replace the CA too (invalidates trust installed anywhere)
rm tools/mock-store/pki/*.pem tools/mock-store/pki/*.key   # remove everything generated
```

- Needs `openssl` (OpenSSL 1.1.1+ or LibreSSL 3+; both tested). Keys are EC P-256, mode `0600`.
- Idempotent: an existing CA is never replaced without `--force`; a missing or soon-expiring server
  certificate is reissued from it. It prints the CA path and SHA-256 fingerprint, never key material.
- CA: valid 10 years, `CA:TRUE, pathlen:0`, `keyCertSign, cRLSign`, **critical name constraints**
  limited to `golpo.test`, `localhost`, `127.0.0.0/8`, `::1` and `10.0.2.2`, so a leaked CA key cannot
  impersonate any other site for a client that honours constraints.
- Server certificate: valid 397 days (Apple platforms reject more than 398), `serverAuth`, SANs
  `mock-store.golpo.test`, `localhost`, `127.0.0.1`, `::1`, `10.0.2.2` (the Android emulator's alias for the host).
- Generated files are git-ignored (`pki/.gitignore`) and a test fails if a private key is ever tracked
  under `tools/mock-store/`.

**The CA is for development only.** Never install it in a system, browser or phone trust store that is
used for normal browsing; trust it only inside an emulator, simulator or debug build.

## Endpoints so far

| Method and path | Auth | Answer |
| --- | --- | --- |
| `GET /healthz` | none | `200 {"status":"ok"}`; touches no state. |
| `GET /about` | none | `200` with `name`, `description`, `version`, `scheme`, `schemeStatement`, `statement` (the no-third-party-DRM statement) and `notice`. |
| `GET /v1/titles` | none | Catalogue search, see below. |
| `GET /v1/titles/:id` | none | Title details with chapters, digests and sizes. |
| `GET /v1/titles/:id/sample` | none | Unencrypted MP3 sample clip (10 s). |
| `GET /v1/titles/:id/cover` | none | Generated PNG cover. |
| `GET\|POST /oauth/authorize` | none | Sign-in page and code issuance, see below. |
| `POST /admin/reset` | `x-control-token` | `200 {"status":"reset"}`: state returns to the seed, faults cleared. |

Errors always have the body `{"error": "<code>", "message": "<text>"}`: `not-found` (404),
`method-not-allowed` (405, with `Allow`), `unsupported-media-type` (415), `invalid-json` (400),
`payload-too-large` (413), `unauthorized` (401, admin token missing or wrong), `admin-disabled` (403),
`internal-error` (500). Catalogue codes: `unknown-marketplace`, `invalid-limit`, `invalid-query`,
`invalid-parameter` (unknown or repeated query name), `invalid-page-token` (all 400), `title-not-found`,
`title-not-available` (404), `range-not-satisfiable` (416).

## Catalogue (task REF-404)

`seed/catalogue.json` holds 14 public-domain titles (authors who died in 1925 or earlier, original-language
texts only so no translator copyright applies; each title records `publicDomain.firstPublished`,
`authorDeathYear` and the basis, and seed validation refuses anything later than 1925). The narrator
credit is the fictional "Golpo test audio". Marketplace cases: available everywhere (`dracula`), in one
marketplace only (`moby-dick` us, `through-the-looking-glass` uk), unavailable in one
(`the-picture-of-dorian-gray` not in us), not credit-eligible (`a-christmas-carol`), series (`Alice`).
There is no price field anywhere (unknown seed fields are an error); a title is acquired with one credit
when `creditEligible` is true.

**Search** `GET /v1/titles?q=&marketplace=&limit=&pageToken=`: `q` (optional, at most 200 characters)
matches title and authors, case, accent and punctuation blind, every word must occur; empty `q` lists
everything. `marketplace` defaults to `us`; an unknown value is 400 `unknown-marketplace`. Results are
ordered by normalised title then id. `limit` is 1 to 50 (default 20). `nextPage` (only when more results
exist) is an opaque token (at most 512 characters) bound to the same `q` and marketplace and passed back
as `pageToken`; anything else is 400 `invalid-page-token`. Body: `{ marketplace, total, items, nextPage? }`.
Item: `id, title, authors, narrators, language, releaseDate, durationSeconds, series?, creditEligible,
marketplaces, coverPath, samplePath`. Unknown query names are refused.

**Details** `GET /v1/titles/:id[?marketplace=]` adds `description`, `publicDomain`, `sampleSeconds`,
`sizeBytes` (total, standard quality), `qualities` and `chapters[] = { index, title, durationSeconds,
audioSha256, audio: { standard: { sizeBytes, sha256 }, high: { ... } } }`. `audioSha256` is the digest of
the plain standard-quality chapter file (what decryption must give back). With `marketplace` the title
must be on sale there (404 `title-not-available`).

**Sample** `GET|HEAD /v1/titles/:id/sample`: no sign-in, `audio/mpeg`, 10 s, single byte ranges (206/416),
`ETag` and `If-None-Match` (304), `Cache-Control: public, max-age=3600`. Chapter files are not served by
these routes; they come with a purchase (later task).

**Generated audio** (`src/catalogue/`): nothing is committed or written to disk. Chapter files are
silent MP3 (MPEG-1 Layer III, 44.1 kHz, constant bit rate) built by hand from valid frames with an ID3v2.3
title tag, so no encoder or dependency is needed, every file has a distinct, stable SHA-256 and the bytes
are the same in every process. `standard` is 64 kbps mono (about 8 KB per second), `high` is 128 kbps stereo
(about 16 KB per second); chapters last 5 to 10 seconds, so the whole catalogue is a few MB. The files
decode with ffmpeg and macOS CoreAudio (`afinfo`); they contain silence, not speech or tones. Covers are
generated 240 px PNG gradients.

## Sign-in (task REF-406)

`GET /oauth/authorize` renders the sign-in page; the form posts back to the same path with the same query string
(the body holds only `username`, `password`, `form_token`, and `cancel=1` for the Cancel button). The token
endpoint (`POST /oauth/token`) is task REF-407. Authorization code flow with PKCE:

- Parameters (each at most once; others, including `scope`, are ignored): `response_type=code`, `client_id`
  (`org.golpo.mockstore`), `redirect_uri` (byte-for-byte equal to `golpo-plugin://callback/org.golpo.mockstore` or
  `golpo-open-plugin://callback/org.golpo.mockstore`: no case, prefix, query, slash or encoding leniency), `state`
  (required, 1 to 512 printable ASCII, echoed unchanged), `code_challenge` (43 base64url characters) and
  `code_challenge_method=S256`. `plain` and a missing method are refused.
- Order: client, then redirect address (failure: HTML error page, status 400, never a redirect, the address is not
  echoed); then, with the address trusted, `response_type` (`unsupported_response_type`), `state`, PKCE
  (`invalid_request`): these 303 to the callback with `error`, `error_description` and `state` (when valid).
- Wrong password and unknown user give the same 200 page ("The username or password is incorrect."), the
  parameters kept, the username re-shown, a fresh form token. Checks are constant time and an unknown user costs
  one decoy comparison. There is no lock-out (the spec has none).
- Success: 303 to the callback with `code` and `state`. Cancel: 303 with `error=access_denied` and `state`.
- Form token: `v1.<expiry>.<HMAC-SHA256>` bound to client, redirect address, state and challenge, keyed with a
  per-process random secret, valid 10 minutes, stateless. A missing, altered, expired or foreign token re-renders
  the page with status 400. Cancel needs no token (it only redirects to a validated address).
- Codes: 32 random bytes (base64url, 43 characters), 60 s lifetime on the injectable clock, stored in
  `state.authorizationCodes` as `{ code, clientId, redirectUri, codeChallenge, codeChallengeMethod: 'S256',
  accountId, issuedAt, expiresAt, used }` for the token task; expired ones are pruned on issue; reset clears them.
- Headers on every page: `Content-Security-Policy: default-src 'none'; style-src 'nonce-...'; form-action 'self'
  golpo-plugin: golpo-open-plugin:; frame-ancestors 'none'; base-uri 'none'`, `X-Frame-Options: DENY`,
  `Referrer-Policy: no-referrer`, `Cache-Control: no-store`, `X-Content-Type-Options: nosniff`. `form-action`
  lists the callback schemes because Chromium applies it to the redirect after the POST (checked in Chromium: the
  redirect to `golpo-plugin://` goes through); the server-side exact match remains the real check.
- No scripts, fonts, images or other resources. Logs never carry queries, bodies, passwords or codes.

## Chosen wire format (shared with `tools/test/support/mock-store.js`, `WIRE` and `SEED`)

Task REF-401's provisional paths and names are kept unless noted: `/healthz`, `/about`, `/v1/titles`,
`/oauth/authorize`, `/oauth/token`, `/oauth/revoke`, `/v1/account`, `/v1/library`, `/v1/purchases`,
`/admin/faults`, `/admin/reset`, `/admin/config`; control header `x-control-token`; error body
`{"error": code}` as above; client id `org.golpo.mockstore`. Later tasks record further decisions
here.

## Seed (`seed/`)

- `users.json`: `reader` (3 credits), `empty` (0), `other` (3); all with the password
  `golpo-test-password` (a fixture value, never a secret).
- `clients.json`: client `org.golpo.mockstore` with the two registered redirect addresses.
- `catalogue.json`: marketplaces `us`, `uk`, `de`; 14 public-domain titles (see above).

The seed is validated when the service starts; a malformed file stops it with a message naming the
file and field. State lives in memory only, is a deep copy of the seed, and `reset` replaces it with a
new deep copy (no object is shared between resets).

## Reset

- Over HTTP: `POST /admin/reset` with the `x-control-token` header. The comparison is constant time;
  a missing or wrong token answers 401 and with no token configured the interface is disabled (403).
- In process (tests): `createApp(...).reset()`.

## Code layout and adding routes

```
src/main.ts          entry: environment, listen, graceful shutdown on SIGINT and SIGTERM
src/app.ts           createApp({ seedDir, clock, log, port, host, controlToken, ... })
src/config.ts        environment variables and defaults
src/service.ts       Service (store, config, version) and the RouteModule type
src/http/            router (404 and 405), strict JSON and size-limited body reading, errors, control token guard
src/state/           seed loading and validation, in-memory Store with reset and the injectable Clock
src/routes/          one module per feature; index.ts lists them
seed/                seed JSON
test/                vitest
```

A later task adds `src/routes/<feature>.ts` exporting a `RouteModule` (`(service) => Route[]`),
adds one line to `src/routes/index.ts`, and adds its collections to `MockState` in
`src/state/store.ts` (seeded or empty in `freshState`, so reset covers them). Request logging is one
line per request (`METHOD /path status Nms`) and never contains headers, query strings or bodies, so
no token or key reaches the log.
