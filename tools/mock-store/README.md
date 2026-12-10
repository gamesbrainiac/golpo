# Golpo mock store

A **Golpo test fixture** that imitates an audiobook store (catalogue, accounts, credits, purchases,
downloads) so the reference store plugin and the app can be tested end to end without a real store.

**Statement of scheme.** This service implements Golpo's own test scheme (standard AES-256-CTR with
content keys delivered by a licence endpoint, scheme name `golpo-mock-aes`). It is not Audible or any
other store. It implements no third-party DRM and cannot be used to decrypt any third-party content.
The same statement is served by `/about` (and, in a later task, a header on licence responses).

**Never deploy this service publicly.** It is a test double with seeded passwords and an unprotected
in-memory state. It binds to loopback (`127.0.0.1`) unless `MOCK_STORE_HOST` says otherwise.

Status: skeleton (task REF-402). Catalogue, sign-in, tokens, purchases, library, downloads, licence,
faults, TLS, packages and the podman image arrive in tasks REF-403 onward (openspec change
`add-reference-plugins`, group 4).

## Run

Needs Node 22.18 or newer (it runs the TypeScript sources directly through Node's type stripping, so
there is no build step and no runtime dependency).

```sh
npm --prefix tools/mock-store ci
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
| `MOCK_STORE_MAX_BODY_BYTES` | `1048576` | Largest accepted request body (413 above it). |

## Endpoints so far

| Method and path | Auth | Answer |
| --- | --- | --- |
| `GET /healthz` | none | `200 {"status":"ok"}`; touches no state. |
| `GET /about` | none | `200` with `name`, `description`, `version`, `scheme`, `schemeStatement`, `statement` (the no-third-party-DRM statement) and `notice`. |
| `POST /admin/reset` | `x-control-token` | `200 {"status":"reset"}`: state returns to the seed, faults cleared. |

Errors always have the body `{"error": "<code>", "message": "<text>"}`: `not-found` (404),
`method-not-allowed` (405, with `Allow`), `unsupported-media-type` (415), `invalid-json` (400),
`payload-too-large` (413), `unauthorized` (401, admin token missing or wrong), `admin-disabled` (403),
`internal-error` (500).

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
- `catalogue.json`: marketplaces `us`, `uk`, `de`; titles are added by the catalogue task.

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
