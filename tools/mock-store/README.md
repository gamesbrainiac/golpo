# Golpo mock store

A **Golpo test fixture** that imitates an audiobook store (catalogue, accounts, credits, purchases,
downloads) so the reference store plugin and the app can be tested end to end without a real store.

**Statement of scheme.** This service implements Golpo's own test scheme (standard AES-256-CTR with
content keys delivered by a licence endpoint, scheme name `golpo-mock-aes`). It is not Audible or any
other store. It implements no third-party DRM and cannot be used to decrypt any third-party content.
The same statement is served by `/about` and by the headers `X-Golpo-Scheme: golpo-mock-aes` and `X-Golpo-Notice`
on every licence response.

**Never deploy this service publicly.** It is a test double with seeded passwords and an unprotected
in-memory state. It binds to loopback (`127.0.0.1`) unless `MOCK_STORE_HOST` says otherwise.

Status: complete service: catalogue, TLS, sign-in, tokens, accounts, purchases, library, encrypted downloads,
the licence endpoint, fault injection and the development-signed plugin package (tasks REF-402 to REF-413). It
runs in a podman container (local) or as plain Node (CI and machines without podman). Contents: Run, Plain Node,
Running in a container, Configuration, TLS and the development CA, Development names, Endpoints (including the admin
and fault endpoints), Plugin package, Seed (users and credits), Fault injection, and Reaching it from a device. The
scheme and its key delivery are under Content protection and Licence.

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

## Plugin conformance against the live store (`make mock-store-conformance`)

`make mock-store-conformance` (`tools/mock-store/conformance.sh`) starts the store as plain Node, runs
`golpo-plugin test --conformance --config conformance/live-samples.json --live conformance/live.json` in
`plugins/org.golpo.mockstore` (search, source and account over real HTTPS, with its sign-in, a credit purchase of
`dracula`, the download descriptor and sign-out), and stops the store again, also on failure; the log stays in
`build/mock-store-node.log` and is printed on failure. `--live` is a harness option only: the plugin keeps the app's
rules (https, allowlist, port 443 in its URLs), and the harness connects `mock-store.golpo.test` to `127.0.0.1:8443`
itself, trusting the development CA (public certificate only), with no `/etc/hosts` entry and no root. It refuses a
mapping to anything but a loopback address. The run signs in as the seeded `reader` and spends one credit, so run it
against a fresh store (the script starts one). CI: the `mock-store` job.

## Plain Node (`make mock-store-node`)

The same sources and seed as the container, run by Node directly. The GitHub Actions `mock-store` job uses
this (the hosted container runs no podman); so can you, without podman.

```sh
make mock-store-node        # PKI if missing, plugin package, start in the background, wait up to 10 s for /healthz
make mock-store-node-stop   # stop the process this checkout started
```

- Needs Node 22.18 or newer, `openssl` and `curl`, and `npm --prefix plugins/org.golpo.mockstore ci` (the plugin
  package is built by `make mock-store-plugin`, which the target runs first; `MOCK_STORE_SKIP_PLUGIN=1` skips it).
- The development PKI is generated into `tools/mock-store/pki/` (git-ignored) when it is missing; an existing CA is kept.
  Nothing with a private key is committed.
- Listens on `https://127.0.0.1:8443`. Options (environment): `MOCK_STORE_BIND` (default `127.0.0.1`),
  `MOCK_STORE_PORT` (default `8443`), `MOCK_STORE_WAIT_SECONDS` (default `10`), `MOCK_STORE_CONTROL_TOKEN`
  (default on `127.0.0.1`: the development token `golpo-mock-store-control`, the one the BDD suite uses; on any other
  address a new random one for each start, neither printed nor logged).
- **`MOCK_STORE_BIND=0.0.0.0` listens on every interface**, but the store drops each connection that does not come from
  this computer, before TLS, and logs the address once (`refused peer <address>`).
- **`MOCK_STORE_ALLOW_NETWORK=1` lets other computers in.** That exposes a development service with seed credentials to
  everyone on the local network. Use it only on a network you trust, for example to reach the store from a physical
  tablet, and stop it afterwards. The container image sets it, because there every peer comes from podman's network;
  `container.sh` and the pod publish the port on `127.0.0.1` only.
- The process id is in `build/mock-store-node.pid` and the log in `build/mock-store-node.log`. The stop target
  signals only that pid, and only while the process still runs `src/main.ts`; it never kills by name.
- Health check (the name needs `--resolve` unless the environment resolves it, see Development names):
  `curl -s --cacert tools/mock-store/pki/ca.pem --resolve mock-store.golpo.test:8443:127.0.0.1 https://mock-store.golpo.test:8443/healthz`.
- CI: the `mock-store` job in `.github/workflows/ci.yml` runs `make mock-store-node`, the health check,
  `npm --prefix tools/mock-store test` (the service contract tests, every endpoint and every fault) and the stop target.

## Running in a container (podman only)

The store runs in a podman container built from `Containerfile` (base: the official `node:24.8.0-alpine`
image, pinned by its index digest; the service runs as the image's non-root `node` user, uid 1000, with no
dependencies installed and no key or certificate baked in). Docker is never used in this project.

```sh
make mock-store-up     # generates the development PKI if missing, builds the image, podman run (detached)
make mock-store-kube   # the same through podman kube play tools/mock-store/mock-store.kube.yaml --replace
make mock-store-down   # stops and removes whichever of the two is running; succeeds when nothing is
```

- Health check (over TLS with the development CA; the service has no plain-HTTP listener):
  `curl -s --cacert tools/mock-store/pki/ca.pem https://localhost:8443/healthz` answers `{"status":"ok"}`.
  `make mock-store-up` and `make mock-store-kube` wait up to 10 seconds for it and print `podman logs` if it
  does not answer. Running either target again replaces the earlier container or pod.
- Only `127.0.0.1:8443` is published on the host. The container's TLS certificate and key are mounted
  read-only from `tools/mock-store/pki/` (`server.pem`, `server.key`); the CA key is never mounted and no
  key is put in the image. The container has a read-only root filesystem, all capabilities dropped and
  `no-new-privileges`.
- Requirements: `podman`, and on macOS a running machine (`podman machine start`). The targets fail with a
  message when podman is missing or its machine is not running; they never start or create a machine.
- Stop it with `make mock-store-down`. Check that nothing is left with `podman ps -a`.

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
| `MOCK_STORE_PLUGIN_DIR` | `plugin-dist/` next to this file | Folder with the built reference plugin package, see Plugin package. |
| `MOCK_STORE_MAX_BODY_BYTES` | `1048576` | Largest accepted request body (413 above it). |
| `MOCK_STORE_CONTENT_SECRET` | random per process | Master secret of content protection: 64 to 256 hex digits (32 to 128 bytes). Set it for reproducible keys, IVs and digests; never logged. See Content protection. |
| `MOCK_STORE_FIXTURES` | unset | `1` turns on fixtures mode (recorded LibriVox and archive.org answers, see Fixtures mode). HTTPS only. |
| `MOCK_STORE_FIXTURES_TLS_CERT` | none (required in fixtures mode) | Certificate (PEM) for exactly `librivox.org`, `archive.org` and `dn720001.ca.archive.org`; anything else is refused at startup. |
| `MOCK_STORE_FIXTURES_TLS_KEY` | none (required in fixtures mode) | Its private key (PEM). |
| `MOCK_STORE_FIXTURES_DIR` | `plugins/org.golpo.librivox/fixtures/` | Folder of recorded fixtures (SDK fixture format 1). |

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
  `mock-store.golpo.test` and `localhost` only. It names no IP address: with addresses in it, Flutter's TLS
  library on Android refuses the chain because of the CA's IP name constraints (seen on the emulator).
- Generated files are git-ignored (`pki/.gitignore`) and a test fails if a private key is ever tracked
  under `tools/mock-store/`.

**The CA is for development only.** Never install it in a system, browser or phone trust store that is
used for normal browsing; trust it only inside an emulator, simulator or debug build.

## Development names

The development name is `mock-store.golpo.test` (also `localhost`). The server certificate lists exactly those names and is signed by the development CA
(`tools/mock-store/pki/ca.pem`, see TLS). The name does not resolve by itself: the environment provides name
resolution (see Reaching it from a device); `curl --resolve mock-store.golpo.test:8443:127.0.0.1` does it for one call.

## Fixtures mode (task 6.3, REF-603; development only)

With `MOCK_STORE_FIXTURES=1` the same listener also answers, over TLS, for the recorded LibriVox host names
`librivox.org`, `archive.org` and `dn720001.ca.archive.org` (exactly the DNS responder's fixture names and
`devFixtureHosts` in `dev_hosts.dart`; `test/fixtures-mode.test.ts` keeps the lists equal), so the LibriVox
journey can run with no outside network. Off by default; it never serves plain HTTP.

- **Routing**: the certificate is chosen by the TLS server name (SNI): a fixture name gets the fixtures
  certificate, every other name the store's. A request is answered from the fixtures when its `Host` is a fixture
  name; the `Host` and the server name must then be the same, otherwise `421 misdirected-request` (a connection
  opened for one site is never answered as another). Store routes are unchanged.
- **What is served**: the LibriVox plugin's own recorded fixtures (`plugins/org.golpo.librivox/fixtures/*.json`,
  read in place, not copied; the `debrid/` subfolder is not loaded). They were recorded on 2026-12-10 and trimmed,
  with every header but `content-type`, `location` and `retry-after` dropped (see that folder's README); no
  cookie, token or e-mail address is in them (checked by the test). Matching is by host, path and the query as a set.
  The first recorded response for a request always answers. A request recorded only as an `offline` failure is
  answered by closing the connection. Anything unrecorded is `404`; any method but GET and HEAD is `405`.
- **Audio**: short silent MP3s (5 s, 64 kbps mono, about 40 KB) generated in memory by `src/catalogue/audio.ts`;
  no real recording is served. Archive metadata (`/metadata/<id>`) is served with each sized `.mp3` entry's
  `size` replaced by the size of the MP3 served for it (the host checks sizes); an entry without a size stays
  without one. `archive.org/download/<id>/<file>` answers `302` to `dn720001.ca.archive.org/0/items/<id>/<file>`
  (the recorded Dracula redirect is kept as recorded), which serves the MP3 with byte ranges.
- **Certificate**: `MOCK_STORE_FIXTURES_TLS_CERT` and `_KEY` must be given; there is no default file. The
  certificate must be an end-entity certificate naming exactly the three names above (DNS names only); any other
  name, a wildcard, an IP address or a CA certificate is refused at startup. **How a developer obtains this
  certificate is not settled yet**: the development CA of `pki/gen.sh` is name-constrained to `golpo.test` and
  `localhost` and cannot issue it, and no fixtures CA exists. Until that is decided, fixtures mode is exercised
  only by `test/fixtures-mode.test.ts`, with a throwaway self-signed certificate made in a temporary folder.
- **Container**: the image holds no plugin fixtures; a podman run in fixtures mode would need the fixtures folder
  and the certificate mounted read-only (not set up yet).

```sh
cd tools/mock-store && npm test -- fixtures-mode
# plain Node, given a certificate for the three names (see above):
MOCK_STORE_FIXTURES=1 MOCK_STORE_FIXTURES_TLS_CERT=<cert.pem> MOCK_STORE_FIXTURES_TLS_KEY=<key.pem> make mock-store-node
curl -s --cacert <its CA> --resolve librivox.org:8443:127.0.0.1 \
  'https://librivox.org:8443/api/feed/audiobooks?format=json&extended=1&limit=20&title=dracula'
make mock-store-node-stop
```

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
| `POST /oauth/token` | none (public client) | Code exchange and refresh, see Tokens. |
| `POST /oauth/revoke` | none | Token revocation (RFC 7009), see Tokens. |
| `GET /v1/account` | bearer | `200 {displayName, credits, ownedCount}`, read live: `credits` is the integer balance, `ownedCount` the size of the account's library. |
| `POST /v1/purchases` | bearer | Credit-only acquisition, idempotent, see Purchases. |
| `GET /v1/purchases/:id` | bearer | The caller's own purchase (same body as the 201), see Library. |
| `GET /v1/library` | bearer | The caller's owned titles, paged, see Library. |
| `GET /v1/library/:id` | bearer | Entitlement check for one title, see Library. |
| `GET /v1/titles/:id/licence?quality=` | bearer | Content key, per-file IVs and fresh signed URLs of an owned title, see Licence. |
| `GET\|HEAD /v1/downloads/:purchaseId/:quality/:chapter` | signed URL (no bearer) | Encrypted chapter file with ranges, see Content protection. |
| `GET\|HEAD /plugins/org.golpo.mockstore.golpo` | none | The development-signed reference plugin archive, see Plugin package. |
| `GET\|HEAD /plugins/org.golpo.mockstore/:file` | none | One file of its unpacked form (`manifest.json`, the bundle, `signature`). |
| `POST /admin/reset` | `x-control-token` | `200 {"status":"reset"}`: state returns to the seed, faults cleared. |
| `GET\|POST\|DELETE /admin/faults` | `x-control-token` | List, switch on and clear faults, see Fault injection. |
| `POST /admin/config` | `x-control-token` | `{"downloadUrlTtlSeconds": n}` sets the download URL lifetime, see Content protection. |

Errors always have the body `{"error": "<code>", "message": "<text>"}`: `not-found` (404),
`method-not-allowed` (405, with `Allow`), `unsupported-media-type` (415), `invalid-json` (400),
`payload-too-large` (413), `unauthorized` (401, admin token missing or wrong), `admin-disabled` (403),
`internal-error` (500). Catalogue codes: `unknown-marketplace`, `invalid-limit`, `invalid-query`,
`invalid-parameter` (unknown or repeated query name), `rate-limited` (429, only from the fault), `unknown-account` (404, admin), `invalid-page-token` (all 400), `title-not-found`,
`title-not-available` (404), `range-not-satisfiable` (416). Library codes: `not-entitled` (403), `purchase-not-found` (404). Download codes: `url-invalid`, `url-expired` (403).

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
audioMimeType (`audio/mpeg`), marketplaces, coverPath, samplePath`. Unknown query names are refused.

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
endpoint is described under Tokens. Authorization code flow with PKCE:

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
  accountId, issuedAt, expiresAt, used, familyId? }` for the token endpoint; expired ones are pruned on issue; reset clears them.
- Headers on every page: `Content-Security-Policy: default-src 'none'; style-src 'nonce-...'; form-action 'self'
  golpo-plugin: golpo-open-plugin:; frame-ancestors 'none'; base-uri 'none'`, `X-Frame-Options: DENY`,
  `Referrer-Policy: no-referrer`, `Cache-Control: no-store`, `X-Content-Type-Options: nosniff`. `form-action`
  lists the callback schemes because Chromium applies it to the redirect after the POST (checked in Chromium: the
  redirect to `golpo-plugin://` goes through); the server-side exact match remains the real check.
- No scripts, fonts, images or other resources. Logs never carry queries, bodies, passwords or codes.

## Tokens (task REF-407)

The client (`org.golpo.mockstore`) is **public**: no secret, PKCE is the proof. Both endpoints take
`application/x-www-form-urlencoded` only (anything else: 400 `invalid_request`), each parameter at most once
(a repeat is `invalid_request`), unknown parameters are ignored. Every answer, success or error, carries
`Cache-Control: no-store` and `Pragma: no-cache`.

**`POST /oauth/token`, `grant_type=authorization_code`**: `code`, `redirect_uri`, `client_id`, `code_verifier`, all
required. Success: `200 {access_token, token_type:"Bearer", expires_in, refresh_token}` (`expires_in` in seconds).
Errors are RFC 6749 5.2 JSON `{error, error_description}` with status 400 (there is no client authentication,
so never 401): `invalid_request` (missing, empty, repeated or oversized parameter, wrong content type, verifier
not 43 to 128 characters of `A-Za-z0-9-._~`), `invalid_client` (unknown `client_id`), `invalid_grant` (unknown,
expired, used or foreign code, redirect address not identical, wrong verifier), `unsupported_grant_type`.
Checks run in that order and the descriptions never contain a code, verifier or token.

- Code expiry: expired when `expiresAt <= now` (60 s on the injectable clock; valid at 59.999 s).
- **When a code is burned** (`used = true`): the exchange reached the code with a matching `client_id`, the code is
  live (not expired, not used) and `redirect_uri` is identical to the bound one. From then on it is burned whatever
  happens: a wrong verifier burns it (the right verifier afterwards fails). Not burned: a malformed or missing
  parameter, an unknown client, a code bound to another client, a different redirect address, an expired code.
  The verifier is compared in constant time (SHA-256 of both sides) with `BASE64URL(SHA256(verifier))`.
- **Replay**: presenting a used code (matching client) answers `invalid_grant` and revokes the whole family issued
  from it (RFC 6749 4.1.2). A code that was burned by a wrong verifier issued nothing, so there is nothing to
  revoke. Codes are pruned once expired, so a replay after that finds an unknown code (`invalid_grant`, no revocation).

**`grant_type=refresh_token`**: `refresh_token`, `client_id` required. Rotation: a live token is marked rotated and
the answer is a new access and refresh token (same shape as above). `invalid_grant` for an unknown, expired, revoked
or other-client token (another client changes nothing). **Reuse**: a token that was already rotated, or belongs to a
revoked family, revokes the family (the legitimate holder is signed out too) and answers `invalid_grant`. An old
access token of the family stays valid until it expires or the family is revoked (rotation alone does not revoke it).

**Tokens and families**: access and refresh tokens are opaque, `crypto.randomBytes(32)` as base64url (43
characters, 256 bits), never logged. Every sign-in is one *family* (all tokens descended from one code). State
holds only SHA-256 hashes: `state.tokenFamilies[] {id, accountId, clientId, createdAt, expiresAt, revoked}`,
`state.accessTokens[] {hash, familyId, accountId, clientId, issuedAt, expiresAt, revoked}`,
`state.refreshTokens[] {hash, familyId, accountId, clientId, issuedAt, expiresAt, rotated}`; reset clears them.

| Lifetime | Default | Setting (`state.settings`) |
| --- | --- | --- |
| Access token | 15 minutes | `accessTokenTtlSeconds` |
| Refresh token (idle: renewed by each rotation) | 30 days | `refreshTokenTtlSeconds` |
| Whole sign-in (family), absolute | 90 days | `refreshFamilyMaxSeconds` |

All expiries are "expired when `expiresAt <= now`". Expired access tokens and ended families are pruned whenever
tokens are issued, rotated or revoked. Rotated refresh tokens are kept until their family ends so reuse stays
detectable. `accessTtlSeconds()` in `src/oauth/tokens.ts` decides the access lifetime: the `expired-token` fault
(REF-412) hooks in there.

**`POST /oauth/revoke`** (RFC 7009): `token` required, `client_id` and `token_type_hint` optional. The hint is
ignored (both kinds are looked up). A refresh token revokes its whole family; an access token revokes only
itself. Unknown, expired and already revoked tokens answer `200` too (no oracle); success is `200` with an empty
body. An unknown `client_id` is `400 invalid_client`; a known one that does not own the token revokes nothing (still 200).

**Bearer authentication for later tasks**: `requireAccount(store, req)` from `src/http/bearer.ts` returns
`{ account, session }` or throws the 401. Call it first in the handler of every protected route (account, library,
purchases, licence). It reads exactly one `Authorization: Bearer <token>` header (scheme in any case), never the
query string. Missing header: `401`, `WWW-Authenticate: Bearer realm="golpo-mock-store"` (no `error` attribute,
RFC 6750 3.1). Every other failure (second header, other scheme, malformed, unknown, expired or revoked token,
signed-out family, refresh token used as access token): the same with `, error="invalid_token"`. The JSON body is
`{"error":"invalid_token","message":"a valid access token is required"}` in all cases, so nothing says why. Tests
use a probe route registered through `createApp({ extraModules })`.

## Accounts and purchases (task REF-408)

Golpo never handles money, and neither does this store: an account has an integer credit balance and **no money
balance, no price and no card**. Every title costs exactly 1 credit (`CREDIT_COST`), and only a title with
`creditEligible: true` can be acquired.

**`POST /v1/purchases`** (bearer; `requireAccount` runs first). Header `Idempotency-Key` (required): 16 to 128
characters of `A-Za-z0-9._~-` (the host's confirmation token, 22 base64url characters, fits). Body: JSON
(`application/json`), at most 1 KiB, object with exactly the fields `titleId` (catalogue id), `method` (string) and
optionally `marketplace` (default `us`, must be known); an unknown or repeated field is refused. Success:
`201 {id, titleId, method:"credit", credits:1, marketplace, status:"owned", purchasedAt (ISO, injectable clock),
balance (balance right after this purchase)}`. The wire names are those of `WIRE` in `tools/test/support/mock-store.js`
(`/v1/purchases`, `titleId`, `method`, `idempotency-key`); none of them changed.

| Status | Code | When |
| --- | --- | --- |
| 400 | `unsupported-method` | `method` is anything but exactly `credit` (money, card, `Credit`, empty, ...). Decided before any state is read; never changes state. |
| 400 | `invalid-request` | missing or mistyped `method` or `titleId`, malformed id, non-string `marketplace`, unknown field |
| 400 | `duplicate-field`, `invalid-json`, `unknown-marketplace` | repeated field name, bad JSON, marketplace not in the catalogue |
| 400 | `idempotency-key-required`, `invalid-idempotency-key` | header missing, or outside the format (a repeated header is invalid too) |
| 401 | `invalid_token` | no, unknown, expired or revoked token (checked before the body is read) |
| 402 | `insufficient-credits` | balance below 1 |
| 404 | `title-not-found`, `title-not-available` | unknown id; title not on sale in the marketplace |
| 409 | `already-owned` | the account owns the title (a different key than the original purchase) |
| 409 | `idempotency-key-reused` | the key was used for a different title, method or marketplace |
| 413, 415 | `payload-too-large`, `unsupported-media-type` | body over 1 KiB; content type not JSON |
| 422 | `not-credit-eligible` | the title has `creditEligible: false` |

Check order: sign-in, body, method, key, marketplace, **replay** (same account and key), title, availability,
credit eligibility, ownership, balance.

**Idempotency**: the key is scoped to the account. A key seen before for the same account with the same request
(title, method, marketplace) returns the original purchase (status 201, same body including the original
`balance`, header `Idempotent-Replayed: true`) without charging, however often and however long after (no
expiry; records live until reset). The same key with a different request is 409 `idempotency-key-reused`. A new key for
an owned title is 409 `already-owned`. Only successful purchases are recorded, so a failed attempt can be retried
with the same key; a record exists for at most one purchase per account and title, so the store is bounded by
catalogue size times accounts. The key is stored only as a SHA-256 hash.

**Atomicity**: after the body is read the handler has no `await`: the replay check, the ownership and balance
checks, the deduction and the purchase record are one synchronous block, so concurrent requests on the single
thread cannot interleave. Tests send 20 parallel identical requests (one purchase, one charge), 10 parallel
different keys for one title (one 201, nine 409) and parallel purchases of every eligible title by a 3-credit account
(exactly three succeed, balance 0, never negative).

State (`MockState.purchases[]`, empty at start and after reset): `{id, accountId, titleId, method:"credit", credits,
marketplace, balanceAfter, purchasedAt (ms), keyHash, requestHash}`. Ownership is "a purchase exists for the account
and title". Balances (`Account.credits`) change only through a successful purchase, reset or seed.

## Library and entitlement (task REF-409)

All three endpoints are bearer protected (`requireAccount` first, so every 401 case of the wrapper applies and
comes before query validation), send `Cache-Control: no-store, private`, and read only the signed-in account's
purchases. There is **no seeded ownership** (the spec and design have none; seeded accounts start with an empty
library and reset restores that).

**`GET /v1/library?limit=&pageToken=`**: `200 { total, items, nextPage? }`. Items are oldest purchase first (new
purchases append, so paging is stable while buying). Item: `purchaseId, titleId, title, authors, coverPath,
samplePath, method` (`credit`), `marketplace, purchasedAt` (ISO, injectable clock). `limit` is 1 to 50 (default
20), 400 `invalid-limit` otherwise; unknown or repeated query names are 400 `invalid-parameter`. `nextPage` is an
opaque token (at most 512 characters) bound to the account (a hash of its id) and is passed back as `pageToken`;
malformed, forged, out-of-range, search or another account's token is 400 `invalid-page-token`. Paths in the
items are the public catalogue's cover and sample routes. `total` is the account's own count.

**`GET /v1/library/:id`** (`:id` is a catalogue title id): `200` with the library item when owned; `403
not-entitled` when not; `404 title-not-found` for an id not in the catalogue. "Nobody owns it" and "another
account owns it" give the identical 403 answer, so nothing reveals other accounts' libraries (the catalogue is
public, so the 404 reveals nothing). Not a spec endpoint: the BDD and the reference plugin can use it instead
of listing the whole library.

**`GET /v1/purchases/:id`**: the caller's own purchase, body as the purchase 201. Another account's id and an
unknown id are the same `404 purchase-not-found` (spec scenario "Accounts are isolated").

**For later tasks (licence, downloads)**: `src/entitlement.ts` is the only place that decides ownership.
`requireEntitlement(state, account, titleId)` returns the entitling `Purchase` (use `purchase.id` as the
per-purchase key input) or throws `404 title-not-found` (unknown id) or `403 not-entitled`; call it right after
`requireAccount`. `findEntitlement(state, accountId, titleId)` returns the purchase or undefined and
`ownedPurchases(state, accountId)` lists an account's purchases; never filter `state.purchases` by hand.

## Content protection (task REF-410)

Purchased audio is delivered **encrypted** with AES-256-CTR under a key that belongs to one purchase, over
short-lived signed URLs fetched **without** a bearer token (the app's download manager fetches them directly, with
range requests to resume). The licence endpoint that hands out the key and URLs is described under "Licence"
below; it is built from what `src/content/` exports. The construction follows design D8 and
the app's download descriptor (`packages/golpo_plugin_host/doc/host-api-v1.md` section 4.8,
`packages/golpo_core/lib/src/plugins/contracts/download_descriptor.dart`), which wins wherever the two differ.

**Master secret.** `MOCK_STORE_CONTENT_SECRET` (64 to 256 hex digits, 32 to 128 bytes) or, when unset, 32 random
bytes per process (so keys, IVs and URLs change on every restart). Set it for reproducible runs. It is never logged,
never in a response, and `ContentProtection` keeps it in a private field (`util.inspect` and `JSON.stringify` show
`[redacted]`). `createApp({ contentSecret })` takes it as a `Buffer` in tests.

**Derivation** (`src/content/derive.ts`): HKDF-SHA-256 (RFC 5869, node's `hkdfSync`), salt the UTF-8 bytes of
`golpo-mock-store hkdf salt v1`, `info` = the length-prefixed encoding of a list of strings (each field is a 16-bit
big-endian byte length followed by its UTF-8 bytes, so no two lists encode alike):

| Output | `info` fields | Length |
| --- | --- | --- |
| Content key of a purchase | `golpo-mock-aes/v1`, `content-key`, accountId, titleId, purchaseId | 32 bytes |
| IV prefix of a purchase | `golpo-mock-aes/v1`, `iv-prefix`, accountId, titleId, purchaseId | 4 bytes |
| URL signing key (one per service) | `golpo-mock-aes/v1`, `file-url-signing` | 32 bytes |

Purchase ids are random (`pur_` + 96 bits), so two accounts buying the same title get different keys, IVs and
ciphertext. One key serves both qualities and every chapter of a purchase (the app's descriptor has one key per
book); the IVs keep the files apart.

**IV and counter layout** (`src/content/cipher.ts`). The IV is the app's full 16 byte initial counter block,
incremented as one 128-bit big-endian integer per 16 byte block (also node's and OpenSSL's `aes-256-ctr`):

```text
bytes 0..3   IV prefix (per purchase)
byte  4      quality: 1 standard, 2 high
bytes 5..7   chapter index, 0-based, 24-bit big-endian
bytes 8..15  block counter, starts at 0
```

No two files of a purchase share a counter block: files are at most 2^36 bytes (the app's `maxDownloadBytes`), so
at most 2^32 blocks, and the low 64 bits never carry into bytes 0..7, which differ between any two files of a
purchase (quality, chapter). The 128-bit counter never wraps. Files of other purchases use other keys. The tests
check the layout, the carry behaviour of node's cipher and the disjointness at the largest size.

**Encryption at any offset.** The plain chapter MP3 (generated, see Catalogue) is encrypted on the fly: for a range
starting at byte `a` the cipher starts at counter block `IV + floor(a / 16)` and discards `a % 16` keystream bytes,
so nothing before `a` is encrypted. Output is produced in 64 KiB chunks. The same purchase and file always give the
same bytes (resume works across requests, fresh URLs and, with a configured secret, restarts).

**Digests and sizes.** `sizeBytes` and `sha256` describe the **ciphertext**, the bytes the download route serves
(the app's descriptor checks the transferred bytes; CTR adds no tag, so the size equals the plain size). They are
computed by hashing the encrypted chunks as they are produced and remembered per purchase and file. The plain
digest is the catalogue's `audioSha256` (standard) or `chapters[].audio.<quality>.sha256`.

**Signed URLs** (`src/content/signed-url.ts`). Relative, on the store's own origin, like `coverPath`:

```text
/v1/downloads/<purchaseId>/<quality>/<chapter>?expires=<ms since epoch>&sig=<43 base64url characters>
```

`chapter` counts from 1 like the catalogue's `index`. `sig` = HMAC-SHA-256(URL signing key, lengthPrefixed(
`golpo-mock-aes/v1`, `file-url`, `GET`, path, purchaseId, quality, chapter, expires)). Lifetime:
`settings.downloadUrlTtlSeconds`, default 600 s (spec), on the injectable clock; expired when `now >= expires`.

**`GET|HEAD /v1/downloads/:purchaseId/:quality/:chapter`** (no bearer; an `Authorization` header is ignored, it
neither replaces nor spoils the signature):

| Status | Code | When |
| --- | --- | --- |
| 403 | `url-invalid` | missing, malformed, altered or foreign signature; any changed path segment or `expires`; a missing, repeated or extra query parameter; a non-canonical spelling. Nothing says which part failed |
| 403 | `url-expired` | authentic URL past its expiry (only reported after the signature verified) |
| 403 | `not-entitled` | authentic, live URL whose purchase no longer exists (after a reset; the store has no refunds) |
| 416 | `range-not-satisfiable` | `Content-Range: bytes */<size>` |
| 200 / 206 | | ciphertext, `application/octet-stream` |

Checks run in that order: query and path shape, HMAC (`timingSafeEqual` over 32 byte buffers), expiry, purchase,
then the file is encrypted. Ranges: one `bytes=a-b`, `bytes=a-` or `bytes=-n` gives 206 with `Content-Range`
(`b` past the end is clipped, `-n` larger than the file is the whole file); a first byte at or past the end, `b < a`
or `-0` give 416; several ranges, other units and malformed values are ignored (200, whole file), as on the sample
route. Every answer has an exact `Content-Length`, `Accept-Ranges: bytes`, a strong `ETag` (the ciphertext SHA-256 in
quotes: the same for every URL of one purchase and file, different between purchases and files), `Cache-Control:
private, no-store`, `Referrer-Policy: no-referrer` and `nosniff`. `If-Range` honours the range only when it equals
the ETag exactly (a weak tag or a date gives 200 with the whole file). HEAD answers the same headers without a body.
The request log has the path only (purchase id, quality, chapter), never `expires` or `sig`.

**`POST /admin/config`** (`x-control-token`): JSON `{ "downloadUrlTtlSeconds": 1..86400 }` sets the lifetime of
URLs issued from then on; answers `200 { downloadUrlTtlSeconds }`, `400 invalid-request` for anything else. Reset
restores 600.

## Licence (task REF-411)

**`GET /v1/titles/:id/licence?quality=standard|high`** (bearer): the content key, the per-file IVs and freshly
signed URLs for an owned title. The most sensitive response of the store.

- Checks, in this order: bearer token (`401 invalid_token`, see Tokens), query (`400 invalid-parameter` for an
  unknown or repeated name, `400 invalid-quality` for anything but exactly `standard` or `high`), title and
  ownership through `requireEntitlement` (`404 title-not-found`, `403 not-entitled`; the 403 body is identical
  whether nobody or another account owns the title). Only `GET`; other methods give `405` with `Allow: GET`.
- `quality` defaults to **`standard`**: the catalogue's `audioSha256` is the standard file's digest, so a client
  that names nothing can compare its decrypted file with the catalogue. The reference plugin passes its quality
  setting. The key is the same for both qualities (the IVs differ, byte 4 of the IV is the quality).
- There is no `marketplace` parameter: the marketplace only gates a purchase; an owned title is licensed everywhere.
- Body (`200`):

```json
{
  "scheme": "aes-256-ctr",
  "key": "<32 bytes, canonical standard base64>",
  "perFile": true,
  "quality": "standard",
  "titleId": "dracula",
  "expiresAt": "2026-03-01T10:10:00.000Z",
  "files": [
    {
      "chapterIndex": 0,
      "quality": "standard",
      "url": "/v1/downloads/pur_.../standard/1?expires=1772359800000&sig=...",
      "sizeBytes": 123456,
      "sha256": "<64 lower-case hex digits of the CIPHERTEXT>",
      "iv": "<16 bytes, canonical standard base64>",
      "mimeType": "audio/mpeg"
    }
  ]
}
```

  `files` has one entry per chapter in playback order (`chapterIndex` counts from 0, the URL's chapter from 1).
  `url` is relative, on the store's own origin (like `coverPath`); the plugin prefixes the origin. `expiresAt` is
  RFC 3339 on the service clock: every URL stops working at that time (`downloadUrlTtlSeconds`, default 600, after
  the request). The names `scheme`, `key`, `perFile`, `expiresAt` and per file `url`, `iv`, `sizeBytes`,
  `sha256`, `mimeType` are exactly the app's download descriptor (host API 4.8), so the plugin maps the
  licence one to one: `contentKey = { scheme, key, perFile }`, `files[i] = { url: origin + url, sizeBytes, sha256,
  iv, mimeType }`, `expiresAt` as is. (REF-401's provisional step used `size`; the steps now read `sizeBytes`.)
  `mimeType` is the type of the **decrypted** file (`audio/mpeg`), as the downloads' own `Content-Type` is the
  generic `application/octet-stream`; the app only validates it as `type/subtype`, so the ambiguity is harmless.
- **Repeat calls** return the same key, IVs, sizes and digests (all derived from the master secret and the
  purchase) and newly signed URLs with a later `expiresAt`; URLs of earlier calls keep working until their own
  expiry. Time is the injectable clock.
- Headers: `Cache-Control: no-store, private`, `Pragma: no-cache`, `Referrer-Policy: no-referrer`,
  `X-Content-Type-Options: nosniff`, `X-Golpo-Scheme: golpo-mock-aes` (the scheme named by the spec) and
  `X-Golpo-Notice` (the test-only and no-third-party-DRM notice). Error answers carry neither scheme header nor key.
- The key is in no other response, header, URL, error body or log line. The request log is
  `METHOD /path status Nms`: no query string (signed URLs carry `sig=`), header or body; internal errors log only
  the error class. `test/licence.test.ts` captures every log line and all console and stdio output over licence
  calls, refusals, downloads with valid and broken signatures, a real sign-in with refresh and token reuse, and
  induced internal errors, and asserts none holds the content keys (base64, unpadded, base64url, hex), IV
  prefixes, the master secret, signatures, bearer or refresh tokens, the authorization code, verifier or password.

**Client recipe** (what the plugin and any other client does):

```js
const lic = await (await fetch(`${origin}/v1/titles/${id}/licence?quality=standard`, { headers: { authorization: `Bearer ${token}` } })).json();
for (const f of lic.files) {
  const res = await fetch(origin + f.url);              // no bearer token: the signature is the credential
  const cipher = Buffer.from(await res.arrayBuffer());  // f.sizeBytes bytes whose SHA-256 is f.sha256
  const d = createDecipheriv('aes-256-ctr', Buffer.from(lic.key, 'base64'), Buffer.from(f.iv, 'base64'));
  const plain = Buffer.concat([d.update(cipher), d.final()]);   // equals the catalogue's chapter file
}
// A URL expired (403 url-expired)? Ask for the licence again: same key and IVs, new URLs.
```

Code behind it: `src/routes/licence.ts` calls `requireAccount`, `requireEntitlement` and
`service.content.licenceContent(purchase, title, quality, now, ttl)`. Lower-level pieces of `src/content/`:
`contentKeyFor(purchase)`, `ivFor(purchase, file)`, `encryptedFileInfo(purchase, title, file)`
(`{ sizeBytes, sha256, iv }`), `signedFileUrl(purchase, file, now, ttlSeconds)` (`{ url, expiresAt }`), with
`file = { quality, chapterIndex }` (0-based). Key and IVs are canonical standard base64 (the app refuses anything
else).

**How a client decrypts** (worked example, `test/vectors/golpo-mock-aes.json`): with master secret
`000102...1f` and purchase `{ id: pur_0123456789abcdef01234567, accountId: u-reader, titleId: dracula }`, the
content key and the IV of each case are given there, with 100 bytes of plain text (00 01 ... 63), the ciphertext and
seek cases. In node:

```js
const d = createDecipheriv('aes-256-ctr', Buffer.from(key, 'base64'), Buffer.from(iv, 'base64'));
const plain = Buffer.concat([d.update(ciphertext), d.final()]);
// resume at byte a: IV + floor(a / 16) as a 128-bit big-endian integer, then drop a % 16 bytes of output
```

The vector file is regenerated with `UPDATE_VECTORS=1 npm test -- crypto` (a test fails when it is stale);
`packages/golpo_core/test/plugins/mock_store_vectors_test.dart` validates its descriptor with the app's own
validator, and the app's decryptor (add-search-and-downloads task 3.9, SRD-309) should decrypt its cases.

## Plugin package (task REF-413)

**These endpoints exist for link installs in development, and the package is development-signed.** They let an
open-flavour development build install the reference plugin `org.golpo.mockstore` by link from the store itself
(there is no registry in v1): `https://mock-store.golpo.test/plugins/org.golpo.mockstore.golpo` (archive) or
`https://mock-store.golpo.test/plugins/org.golpo.mockstore/manifest.json` (unpacked form, the app fetches the
files beside it). The package is signed with the repository's public **TEST ONLY unknown publisher key**
(`packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`), so the app shows it as an unverified
publisher; the first-party key is never used. Release builds never include the plugin: `make bundle-plugins RELEASE=1` refuses it by name and never lists it
(`tools/guardrails/test/bundle-plugins-release_test.sh`).

- **Built, not copied.** `sh tools/mock-store/scripts/build-plugin.sh [out-dir]` builds, signs and packs
  `plugins/org.golpo.mockstore` with the SDK (`pack`, `pack --unpacked`) into the git-ignored `plugin-dist/`
  and verifies both forms with `golpo-plugin verify`. `container.sh` runs it before every image build. Run
  `npm --prefix plugins/org.golpo.mockstore ci` first. Files are read on each request, so rebuilding needs no restart.
- **Freshness.** `main` warns at start when the built version differs from the plugin source's, and
  `test/packages.test.ts` fails unless the served package equals a fresh build of the source byte for byte.
- **Answers.** `GET` and `HEAD` only (405 otherwise), `Content-Length`, a SHA-256 `ETag` (`If-None-Match` gives 304),
  `Cache-Control: no-cache`, `X-Content-Type-Options: nosniff`; `application/octet-stream` for the archive and
  `signature`, `application/json` for the manifest, `text/javascript` for the bundle. A name is served only when
  it equals a regular file found by listing the folder, so `..`, encoded dots or slashes, absolute paths and
  symbolic links answer 404; so does a package that is not built (the message names the build script).

## Reaching it from a device

Facts only; the development trust set-up is not finished (tasks 4.14, 4.18 and 4.19 of `add-reference-plugins`).

- **Android emulator:** the host is `10.0.2.2`. The certificate does not list that address; the name
  `mock-store.golpo.test` needs name resolution from the environment (design D9; see "Emulator set-up").
- **iOS simulator:** it shares the host's network: the host is `127.0.0.1`.
- **Physical device:** it needs the store to listen beyond loopback and to accept others (`MOCK_STORE_BIND=0.0.0.0
  MOCK_STORE_ALLOW_NETWORK=1`, see Plain Node and its warning; the DNS responder takes the second one too), name resolution for `mock-store.golpo.test` provided by the environment (never by the app), and
  the development CA trusted in the development build. The CA is for development builds only: never install it
  for normal use.

### Android development build (task 4.19)

`make build-android-dev` builds the development debug APK (debug only; no store or release target uses it). It is an
`open` flavour build (`--flavor open`, application id `me.nafiulis.golpo.open`, "Golpo Open", at `APK_DEBUG_PATH_OPEN`),
so it installs beside a store build with its own data:

```sh
sh tools/mock-store/pki/gen.sh                    # once per machine: tools/mock-store/pki/ca.pem (git-ignored)
make build-android-dev                            # DEV_HOST_ADDRESS=10.0.2.2, DEV_CA=tools/mock-store/pki/ca.pem
make build-android-dev DEV_FIXTURES=1             # also the recorded LibriVox and archive hosts
```

It sets `GOLPO_DEV_HOSTS`, `GOLPO_DEV_HOST_ADDRESS` and `GOLPO_DEV_CA_PEM`. Gradle copies that PEM into the
debug-only raw resource `golpo_dev_ca`, which `app/android/app/src/debug/res/xml/network_security_config.xml` trusts
under `debug-overrides`. That trust covers the native download engine and the in-app sign-in web view, which a
development build always uses on Android. The download engine skips its private-address refusal only for a listed
name that resolves to exactly `DEV_HOST_ADDRESS`. Ports are unchanged: the app and its download engine connect to
port 443 only, so the emulator journey needs the store reachable on the host's port 443 (the default port
here is 8443).

### Emulator set-up (task 4.21)

The emulator reaches the store as `mock-store.golpo.test` (port 443, the only port the app uses). A small Node
DNS responder (`tools/mock-store/dns/`, plain Node, no podman, no dependency) answers that name with `10.0.2.2`.
With `MOCK_STORE_DNS_FIXTURES=1` it also answers the fixture names (`librivox.org`, `archive.org` and
`dn720001.ca.archive.org`) for the fixtures build; that is off by default, so the real LibriVox plugin is not
pointed at this machine by accident. Every other name is refused: it never forwards or recurses, so while the
emulator uses only this DNS server, nothing else on the internet resolves. A test keeps the full list equal to
`devHostNames` in `dev_hosts.dart`.

```sh
sh tools/mock-store/pki/gen.sh                  # once per machine
make build-android-dev                          # add DEV_FIXTURES=1 for the LibriVox and archive names
make mock-store-emulator-up                     # store on tcp 443 on every interface, plus the responder on udp 53
emulator -avd <your-avd> -dns-server 127.0.0.1  # the emulator flag; the emulator forwards DNS to the Mac
make mock-store-emulator-down                   # stops both
```

`make e2e-android TARGET=emulator` does all of this but the emulator and its settings by itself: it starts both services,
builds a test copy, runs the journey and stops them again ([docs/device-tests.md](../../docs/device-tests.md)).

Run on a local emulator on 2026-12-24 (Play Store image, API 37): link install, sign-in, spending a credit, the
protected download and playback all worked. What it needed beyond the commands above:

- `adb shell settings put global private_dns_mode off`, so Android asks the emulator's DNS server.
- `adb shell settings put global captive_portal_mode 0`, then Wi-Fi off and on. With only this responder, Android
  cannot reach its connectivity check, treats the network as offline and never starts the background download
  ("CONNECTIVITY" unsatisfied). Delete both settings afterwards to restore the defaults.
- A second `-dns-server` does not help: Android then asks the other server for the store's name too and fails.
- The development build names the native download engine (`GOLPO_NATIVE_TRANSFER=1`; it is also the Android
  default since task 3.45), because only that engine has the development exemption; with the Dart engine
  (a build with `GOLPO_NATIVE_TRANSFER=0`) the download is refused as not safe.
- While the emulator uses this responder, other plugins (LibriVox and the rest) cannot reach their sites.


- `make mock-store-emulator-up` is `MOCK_STORE_PORT=443 MOCK_STORE_BIND=0.0.0.0 make mock-store-node` plus
  `make mock-store-dns`; the pair is separate too (`make mock-store-dns`, `make mock-store-dns-stop`).
- **Both listen on all interfaces and answer this computer only.** On macOS an ordinary process may open port 443 and
  port 53 only on all interfaces (it gets "permission denied" on `127.0.0.1`), so the responder binds
  `0.0.0.0:53` and the store `0.0.0.0:443`. Both drop what comes from another address than loopback and log that
  address (`refused peer`); what the emulator sends to `10.0.2.2` arrives from loopback. No sudo is used.
- Responder options (environment): `MOCK_STORE_DNS_ADDRESS` (default `10.0.2.2`; only a plainly written loopback
  or private IPv4 address, otherwise it refuses to start), `MOCK_STORE_DNS_BIND` (default `0.0.0.0`),
  `MOCK_STORE_DNS_PORT` (default `53`). Log (names only): `build/mock-store-dns.log`; pid `build/mock-store-dns.pid`.
  The stop target signals only that pid, and only while it still runs `dns/main.ts`.
- Check it: `dig @127.0.0.1 mock-store.golpo.test +short` prints `10.0.2.2`; `dig @127.0.0.1 example.org +short`
  prints nothing (the answer is REFUSED).
- **Not tested on an emulator.** The responder and the store were checked from the Mac only (`dig`, `curl`). Android's
  "Private DNS" setting, or a browser's own DNS-over-HTTPS, can bypass the emulator's DNS server: leave them off.
- No CI path: no hosted CI service runs an emulator.

## Chosen wire format (shared with `tools/test/support/mock-store.js`, `WIRE` and `SEED`)

Task REF-401's provisional paths and names are kept unless noted: `/healthz`, `/about`, `/v1/titles`,
`/oauth/authorize`, `/oauth/token`, `/oauth/revoke`, `/v1/account`, `/v1/library`, `/v1/purchases`,
`/admin/faults`, `/admin/reset`, `/admin/config`; control header `x-control-token`; error body
`{"error": code, "message": text}` as above (OAuth endpoints use `error_description` instead of `message`); client id `org.golpo.mockstore`. Task REF-407 kept every name in `WIRE` (`/oauth/token`,
`/oauth/revoke`, `grant_type`, `code`, `code_verifier`, `redirect_uri`, `client_id`, `refresh_token`, `access_token`).
REF-409 kept `/v1/library` and the item field `titleId`; the purchase date is `purchasedAt`; page token query name `pageToken`. REF-410 added `/v1/downloads/...` (signed, query `expires` and `sig`), the codes `url-invalid` and `url-expired`, and `POST /admin/config` with `downloadUrlTtlSeconds` (the name the BDD step already used). REF-411 added `GET /v1/titles/:id/licence?quality=` (default `standard`), the codes `invalid-quality`, the headers `x-golpo-scheme` and `x-golpo-notice` and the licence field names above; the file size is `sizeBytes` (REF-401's steps said `size`, now changed). Later tasks record further decisions here.

## Seed (`seed/`)

- `users.json`: `reader` (3 credits), `empty` (0), `other` (3); all with the password
  `golpo-test-password` (a fixture value, never a secret).
- `clients.json`: client `org.golpo.mockstore` with the two registered redirect addresses.
- `catalogue.json`: marketplaces `us`, `uk`, `de`; 14 public-domain titles (see above).

The seed is validated when the service starts; a malformed file stops it with a message naming the
file and field. State lives in memory only, is a deep copy of the seed, and `reset` replaces it with a
new deep copy (no object is shared between resets).

## Fault injection (task REF-412)

Tests (and the owner during a manual journey) tell the store to misbehave, per account or globally. Everything is
behind the control token: every `/admin/*` route answers `401 unauthorized` (one body and
`WWW-Authenticate: X-Control-Token`) when the `x-control-token` header is missing or wrong, compared in constant
time. The token is read **only** from that header (never a query string, never `Authorization`), and with
`MOCK_STORE_CONTROL_TOKEN` unset the whole admin interface answers `403 admin-disabled` (no fault can ever be
switched on). Requests are logged as `METHOD /path status Nms`, so neither the token nor fault parameters reach the log.
Faults live in memory beside the other state: `POST /admin/reset` (or `app.reset()`) clears them with everything else.

| Route | Meaning |
| --- | --- |
| `GET /admin/faults` | `200 {"faults":[{fault, account, times, ...parameters}]}` (`account` is the username or null, `times` the remaining triggerings or null). |
| `POST /admin/faults` | Body (JSON, at most 1 KiB, no unknown or repeated fields) `{"fault": name, "account"?: username-or-id\|null, "times"?: 1..10000, ...parameters}`; `201` with the fault as listed. Setting a fault replaces the one of the same kind and scope. |
| `DELETE /admin/faults` | Clears faults: all, or narrowed by `?account=<username-or-id>`, `?global=true` (not with `account`) and `?fault=<name>`. `200 {"cleared": n}`. |

`account` absent or null makes the fault **global**; an unknown account is `404 unknown-account`. Without `times` a
fault stays on until cleared; with `times` it removes itself after that many triggerings (the meaning of a
triggering is given per fault). When both a per-account and a global fault of one kind exist, the account's wins
(its parameters apply and the global one is not consumed); faults of different kinds combine. A faulted answer
carries no marker header: it is the answer the real condition gives, so a recording of it is indistinguishable.
Wire names (provisional names of REF-401 kept): `expired-token`, `rate-limit`, `slow-response`, `corrupt-file`,
`insufficient-credit`; parameters `retryAfterSeconds`, `delayMs`, `chapter`.

| Fault | Parameters | Behaviour |
| --- | --- | --- |
| `expired-token` | none | The account's access tokens are refused as expired: `401 invalid_token` with the bearer wrapper's exact headers and body. Both effects: existing tokens are refused while it is on, and tokens issued while it is on (sign-in or refresh) are expired on arrival (`expires_in: 0`; the hook is `accessTtlSeconds`). Refresh itself always works, so refresh-and-retry can be tested. A triggering is one refused bearer request; after `times` of them the fault is gone and tokens issued before it work again. |
| `rate-limit` | `retryAfterSeconds` 1..3600 (default 1) | Every `/v1/` API request of the account (a valid bearer token; the catalogue too) answers `429` `{"error":"rate-limited","message":...}` with `Retry-After: <seconds>`, before the handler runs, so nothing changes (a faulted purchase never charges). Global: every `/v1/` request, with or without token. Not `/oauth/*`, `/healthz`, `/about`, downloads or admin. A triggering is one 429. |
| `slow-response` | `delayMs` 1..20000 (default 100; the app gives up after 10000) | The same requests are held for `delayMs` on a timer (other requests are not blocked), then answered normally; a 429 fault may follow. A triggering is one delayed request. |
| `corrupt-file` | `chapter` 0.. (default every chapter) | A GET of a download through a valid signed URL of one of the account's purchases serves the true ciphertext with the **first and last byte of the file inverted** (XOR 0xFF). Length and every header (including `ETag`) are those of the true file, and the licence still reports the true `sha256`, so only the digest check catches it. A range response is the exact slice of the corrupt file. A triggering is one GET (HEAD does not count). With a chapter filter a per-account fault for another chapter does not shadow a matching global one. |
| `insufficient-credit` | none | A purchase that would have succeeded is refused with the real `402 insufficient-credits` status and body; the balance and records do not change and the idempotency key is not recorded. Authentication, validation, replay of an earlier success (201, original result), `already-owned` and the other normal refusals come first. A triggering is one forced refusal (an account that is really out of credits does not use the fault up). |

Order for API requests: route match, then the faults above (slow, then 429; per-account faults need a valid token,
so a bad token still gets its normal 401 first), then the handler with its normal authentication and validation;
`expired-token` acts inside the bearer check, `insufficient-credit` at the balance check.

### Driving a failure journey by hand (curl over TLS)

```sh
CA=tools/mock-store/pki/ca.pem            # the development CA (see TLS); add --resolve if you use the .test name
S=https://localhost:8443                  # MOCK_STORE_CONTROL_TOKEN=dev-token must be set when the store starts
ADMIN=(-H 'x-control-token: dev-token' -H 'content-type: application/json' --cacert "$CA")
curl "${ADMIN[@]}" -X POST $S/admin/faults -d '{"fault":"rate-limit","account":"reader","retryAfterSeconds":30,"times":2}'
curl "${ADMIN[@]}" -X POST $S/admin/faults -d '{"fault":"corrupt-file","account":"reader","chapter":0}'
curl "${ADMIN[@]}" $S/admin/faults                       # what is on
curl "${ADMIN[@]}" -X DELETE "$S/admin/faults?account=reader"
curl "${ADMIN[@]}" -X POST $S/admin/reset                # seed state, no faults
```

Then use the app with the `reader` account: the next two API calls answer 429, and the first chapter downloads
but fails its digest check.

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
src/faults.ts         fault kinds, scope lookup, triggering, corrupt-file bytes (REF-412)
src/http/            router (404 and 405), strict JSON and size-limited body reading, errors, control token guard
src/state/           seed loading and validation, in-memory Store with reset and the injectable Clock
src/routes/          one module per feature; index.ts lists them
src/content/         content protection: key derivation, AES-256-CTR, signed URLs, ranges (REF-410)
seed/                seed JSON
test/                vitest
```

A later task adds `src/routes/<feature>.ts` exporting a `RouteModule` (`(service) => Route[]`),
adds one line to `src/routes/index.ts`, and adds its collections to `MockState` in
`src/state/store.ts` (seeded or empty in `freshState`, so reset covers them). Request logging is one
line per request (`METHOD /path status Nms`) and never contains headers, query strings or bodies, so
no token or key reaches the log.
