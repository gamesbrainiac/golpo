# Design

## Context

See proposal.md (Why). `add-plugin-runtime` fixes the package format (manifest, JCS-canonical signature, `.golpo` zip), the sandbox limits, host API 1.0 and the entry-point contracts (written up in `packages/golpo_plugin_host/doc/host-api-v1.md`, task `add-plugin-runtime/4.13`). `add-search-and-downloads` supplies the search UI, the download manager and host-side AES decryption of descriptors with a `contentKey`. This change builds only on those contracts; requirements live in `specs/plugin-sdk`, `specs/plugin-author-docs`, `specs/plugin-librivox`, `specs/plugin-open-library`, `specs/mock-store` and `specs/plugin-mock-store`.

Code placement:

| Area | Location |
| --- | --- |
| Types (`.d.ts`), project template, CLI (`init`, `build`, `validate`, `pack`, `sign`, `verify`, `keygen`, `test`), harness, mock host, conformance suite, docs | `packages/plugin_sdk/` (`types/`, `template/`, `src/cli/`, `src/harness/`, `src/conformance/`, `docs/`) |
| Author documentation source (Markdown, readable as plain text), generated reference pages, tested sample files, example plugins, docs tooling (sample extractor, coverage, lockstep, link, style and accessibility checks) | `docs/plugins/` (`guides/`, `reference/` generated, `examples/`), `packages/plugin_sdk/src/docs/`; built HTML in `packages/plugin_sdk/docs-dist/` |
| Shared policy and test vectors | `packages/golpo_plugin_host/lib/src/policy.dart` (source of truth), generated `packages/plugin_sdk/policy/limits.json`; vectors in `tools/plugin-fixtures/vectors/` |
| First-party plugins | `plugins/org.golpo.librivox/`, `plugins/org.golpo.openlibrary/` (each: `manifest.json`, `src/`, `test/`, `fixtures/`) |
| Reference plugin | `plugins/org.golpo.mockstore/` |
| Mock store service, `Containerfile`, kube YAML, seed data, PKI scripts, fixture-server mode | `tools/mock-store/` |
| Dev-only host additions (host mapping, development CA) | `packages/golpo_plugin_host/lib/src/policy.dart`, `lib/src/services/fetch/`, `lib/src/install/package_fetch.dart`, `assets/trust/dev/`; `app/android/app/src/debug/` (network security config); `app/lib/platform/downloads/` (engine exemption); `tools/mock-store/dns/`, `tools/ci/ios-sim-trust.sh` |
| Bundling of first-party plugins into the app | `app/assets/plugins/` (development builds), `app/release_plugins/` (release builds), `tools/bundle-plugins.sh`, `make bundle-plugins` |
| Gherkin | `features/plugin-sdk/`, `features/plugin-author-docs/`, `features/plugin-librivox/`, `features/plugin-open-library/`, `features/mock-store/`, `features/plugin-mock-store/` |
| CI | the `docs`, `sdk` and `mock-store` jobs of `.github/workflows/ci.yml`; the plugins' own tests and all journeys run locally only |

## Goals / Non-Goals

**Goals:**
- The SDK harness and the app agree by construction: one pinned QuickJS engine version, one limits file, one set of permission and validation vectors run by both.
- The reference plugin uses only the public host API, so anything it does a third-party store plugin can do, and nothing it needs is private.
- The mock store is deterministic, resettable and fast to start so BDD scenarios can assume seed state and inject faults.
- Every test runs with no outside network.

**Non-Goals:**
- Making the mock store look like any real store's wire protocol, branding or DRM. It is a test fixture with its own simple scheme.
- A registry service or publisher accounts (no registry in v1). Key custody beyond developer-local keys, development keys and the owner-held first-party key.
- Extending host API 1.0. Gaps found while building the reference plugin are recorded as Open Questions and go to a later API minor.

## Decisions

### D1. SDK is TypeScript on Node, harness runs quickjs-ng compiled to WebAssembly

`packages/plugin_sdk/` is an npm package (Node 22 LTS). The CLI bundles with esbuild (single IIFE-free ES script, `target: es2020`, no externals, `--packages=bundle`, deterministic output with sorted metadata). The harness embeds a WebAssembly build of the same pinned quickjs-ng tag that `golpo_plugin_host` vendors, with the same shim rules (no std/os, removed `WebAssembly`/`Atomics`/`WeakRef`, structural serializer) so behaviour matches. The wasm is a build artefact of the shim sources, produced in CI from `packages/golpo_plugin_host/native/` and checked by a test that compares the engine version string and the global-object allowlist snapshot with the app's.

- Alternatives: run the Dart host in the harness (heavy, needs the Dart toolchain for authors; rejected); Node `vm` or `isolated-vm` (V8 semantics differ from QuickJS, limits and globals differ; rejected); a native Node addon of QuickJS (per-platform prebuilds for every author; rejected in favour of wasm).

### D2. One limits file and shared vectors keep the harness honest

`packages/golpo_plugin_host/lib/src/policy.dart` holds the limits (created by `add-plugin-runtime/2.17`). A generator task writes `packages/plugin_sdk/policy/limits.json`; CI fails if the committed JSON differs from regeneration. Manifest, package, allowlist and fetch-safety vectors (`tools/plugin-fixtures/vectors/*.json`: input, expected error codes; written by `add-plugin-runtime/1.20` and `3.13`) are consumed by both `dart test` in `golpo_core`/`golpo_plugin_host` and `vitest` in the SDK. Disagreement fails whichever side is wrong.

- Alternative: reimplement rules in the SDK and trust review; rejected because drift is silent.

### D3. Types are hand-authored from the host API document, gated by a documentation check

`types/host.d.ts` and `types/entry-points.d.ts` are written by hand from `host-api-v1.md` using conditional types keyed on the manifest's capabilities and `apiVersion` (via a generic `definePlugin<Caps, Api>` helper). A script extracts every exported member name and checks that `docs/` mentions it (the "docs match types" scenario). Hand-authoring over generation keeps authoring ergonomics high; the JSON-only host model keeps the surface small.

- Alternative: generate from a JSON Schema shared with Dart; deferred, good future work once the API has several minors.

### D4. Pack and sign reuse the app's canonicalisation

The CLI implements RFC 8785 canonical JSON and ed25519 (`@noble/ed25519`, audited, no native code) and produces the `.golpo` zip in a fixed entry order with fixed timestamps for reproducibility. Cross-checks: `tools/plugin-fixtures/` generates packages in Dart and the SDK verifies them, and the SDK packs packages that `golpo_plugin_host`'s installer validates; both run in CI so a format change cannot pass one side only. Private keys are read from `--key <file>` or `GOLPO_PLUGIN_KEY` and never written to logs.

### D5. First-party plugins are plain TypeScript built by the SDK

Each of `plugins/org.golpo.librivox/` and `plugins/org.golpo.openlibrary/` is an SDK project (`golpo-plugin build/test/pack/sign`). Release signing is `make sign-first-party KEY=<file>`, which the owner runs on their own machine with the first-party key; the target reads the key from the file named, never copies or prints it, and commits nothing. No hosted service holds the key or signs, and an agent runs the target only with the TEST ONLY key. The owner signs only before a release (owner decision of 2026-12-27): until then `make check` accepts a plugin that changed after the last signing and names it, development builds run it signed with the TEST ONLY key, which they and never a product build trust beside the owner's, and `make release-prepare` and a release bundle refuse it. Local builds and CI use a development key. `tools/bundle-plugins.sh` (`make bundle-plugins`) writes two committed bundles (task 2.14): `app/assets/plugins/` with every plugin, for development builds, which replaces the fixture plugin used by `add-plugin-runtime/5.5`; and, with `RELEASE=1`, `app/release_plugins/` with the packages the owner signed. The Gradle and the Xcode build put the second in the place of the first in every release build, whoever starts it, so nothing has to be remembered and the source tree is never changed; the release commands check the folder before and the finished file after the build. Tests use recorded fixtures only; a manual `record` target refreshes them.

### D6. LibriVox plugin mapping

- Search: `https://librivox.org/api/feed/audiobooks` with `format=json`, `extended=1`, `limit=20`, `offset` encoded in the opaque `nextPage`; title or author query parameters by field. The catalogue answers "not found" with an error body that the plugin maps to an empty result.
- Details: same endpoint by `id`, using the sections list for chapters and readers for narrators; the archive item identifier comes from the record's `url_iarchive`.
- Download: `https://archive.org/metadata/<identifier>` gives each file's name and size; the plugin pairs LibriVox sections to MP3 files (64 kbps derivative preferred) and builds `https://archive.org/download/<identifier>/<file>` URLs, which are on the declared `archive.org` domain. Those URLs redirect to download servers such as `dn720001.ca.archive.org` or `ia800204.us.archive.org`; the runtime's wildcard matches one label only, so the manifest declares `*.archive.org`, `*.us.archive.org` and `*.ca.archive.org`, and the fixtures record such a redirect. The host requires `sizeBytes` on every file, so a recording with any file of unknown size is `not-entitled` (owner decision of 2026-12-15). No SHA-256 is available from the archive (MD5/SHA-1 only), so `sha256` is omitted rather than faked.
- Politeness: no spacing across calls (owner decision of 2026-12-15); at most 3 requests per call, 429 and 503 honoured with `Retry-After`; 10 minute response cache keyed by request URL in `host.storage` within quota (oldest entries evicted).

### D7. Open Library plugin mapping and confidence

ISBN: `https://openlibrary.org/isbn/<isbn>.json` then the work record for description; text: `https://openlibrary.org/search.json?title=&author=&limit=10&fields=...`. Confidence for text matches is `0.7 * titleSimilarity + 0.3 * authorAgreement` where similarity is normalised Levenshtein ratio over lowercased, punctuation-stripped strings, clamped to at most 0.95 so only ISBN matches reach 1. Covers use `https://covers.openlibrary.org/b/id/<id>-L.jpg`. A 24 hour lookup cache (200 entries, LRU) lives in `host.storage`.

### D8. Mock store: small Node service, in-memory state with seed snapshot

`tools/mock-store/` is a TypeScript service on Node's built-in `http2`/`https` and `node:crypto`, no web framework, no database: state is in memory, initialised from `seed/*.json` and reset in milliseconds. The image is built from a Node 22 base image on a non-Docker-Hub registry through `podman build -f Containerfile`; run targets are `make mock-store-up` (`podman run`), `make mock-store-kube` (`podman kube play tools/mock-store/mock-store.kube.yaml`) and, for GitHub Actions (which runs no podman) and the iOS journeys, `make mock-store-node` (plain Node, same sources and seed). A guardrail script (`tools/guardrails/no-docker.sh`) fails on docker commands and `Dockerfile` files.

- Scheme (our own, documented in `tools/mock-store/README.md`): per-purchase key = HKDF-SHA256(serverSecret, accountId | titleId | purchaseId); each chapter file is AES-256-CTR ciphertext with a random 16 byte IV stored in the licence; digest is SHA-256 of the ciphertext; download URLs are HMAC-signed with an expiry timestamp. CTR is chosen because it supports range requests, resume and streaming decryption. No third-party format, container or key-wrapping is imitated.
- Audio: a script generates short (5 to 30 s) MP3s per chapter once, committed as seed assets of a few hundred KB total; no real recordings are needed, titles and metadata are public domain.
- Faults: `POST /admin/faults` with a control token from an environment variable (default fixed value for CI, printed at startup) stores flags per account or globally.
- Alternatives: Dart service (reuses language but gains little; Node reuses SDK tooling and keeps the image small; rejected); a real database (needless); WireMock-style static stubs (cannot model credits, rotation or per-purchase keys; rejected).

### D9. TLS and reachability in development

The runtime's HTTPS-only, public-address-only rules are not relaxed for plugins. A compile-time constant `GOLPO_DEV_HOSTS` (default false, never set by any `build-*-store`, `release-*` or open release target, tree-shaken like `GOLPO_STORE_SAFE`) carries an explicit list of development host names (`mock-store.golpo.test` and, in fixtures mode, `librivox.org`, `archive.org` and the recorded `*.us.archive.org` and `*.ca.archive.org` hosts) and enables three narrow changes, each for exactly those names:

1. **Trust**: the development CA (`assets/trust/dev/`, `tools/mock-store/pki/gen.sh`) is trusted for those names by the Dart secure HTTP client used by `host.fetch` and by the package fetcher (`add-plugin-runtime` D5, D14). Android debug builds add `app/android/app/src/debug/res/xml/network_security_config.xml` with a `<debug-overrides>` trust anchor for that CA, which the native download engine and the in-app sign-in web view honour; release builds never contain it. On iOS the script `tools/ci/ios-sim-trust.sh` adds the CA to the simulator keychain (`xcrun simctl keychain booted add-root-cert`), which URLSession and ASWebAuthenticationSession honour.
2. **Address class**: the private-address refusal is skipped only when the name is on the list and the resolved address is the one configured at launch (for example `10.0.2.2` on the emulator, `127.0.0.1` on the simulator). This applies in the Dart client, the package fetcher, and the Android and iOS download engines (`add-search-and-downloads` 3.16, 3.17), which receive the list over their platform channel only in development builds.
3. **Sign-in**: on Android, development builds always use the in-app web view (Custom Tabs would use Chrome's trust store); on iOS the system session is used unchanged.

Name resolution is provided by the environment, never by the app: on a developer machine a small Node DNS responder (`tools/mock-store/dns/`, `make mock-store-dns`, no podman, no dependency; owner decision 2026-12-24 replaces dnsmasq) answers the development names with `10.0.2.2` and the emulator is started with `-dns-server`; for the iOS simulator the Mac's `/etc/hosts` maps them to `127.0.0.1` (lines the owner adds). There is no development registry key; the reference plugin is installed by link (D10, mock-store spec).

- Alternatives: allow plain HTTP or loopback for plugins in debug builds (weakens the tested code path; rejected); a public DNS name that points to 127.0.0.1 (fails the private-address rule, which we keep tested; rejected); skipping the host's fetch in tests (loses the end-to-end proof; rejected); overriding DNS inside the app (cannot reach the system browser or URLSession; rejected).

### D10. Mock-store plugin design

- Tokens: PKCE verifier and state generated per sign-in; the access token, refresh token and expiry stored as secure-storage entries; a single in-flight refresh promise per runtime serialises refreshes; the rotated refresh token is persisted before the new access token is used so a kill mid-refresh cannot lose the family.
- Acquire: the host's confirmation token is passed straight through as `Idempotency-Key`; after a `network` failure the plugin reads the library before treating a new token as a new purchase, which makes retries safe even though the host issues a fresh token.
- Descriptor: licence response mapped one to one; `perFile` IVs; digests of ciphertext become `sha256` so the download manager's integrity check catches the corrupt-file fault before decryption.
- No Wi-Fi setting: the host's per-plugin network setting in `add-search-and-downloads` owns Wi-Fi-only; the plugin cannot see connectivity.
- Sign-in uses `host.auth.callbackUrl` as the OAuth redirect; the mock store registers both flavour addresses. Details return the store's `sampleUrl` and the total `sizeBytes`; `acquire` reads `confirmationToken` from its third argument.
- The plugin declares no confirmation setting: every credit spend shows the host's sheet (project decision). Money purchases are unsupported; the mock store accepts only `credit` and the plugin returns no prices.

### D11. What runs hosted and what runs locally

Hosted, on every push to `main` (`.github/workflows/ci.yml`, jobs `docs`, `sdk` and `mock-store`; no secrets, no podman):
1. SDK: `npm ci`, lint, types, the unit tests that mention no torrent or debrid provider, walkthrough and tutorial, package check.
2. Mock store: `make mock-store-node`, its health check, the service's own contract tests (including every fault) and the conformance run of the reference plugin.

Local only, because the LibriVox plugin carries debrid tests and no torrent or debrid test may run on a hosted service (owner decision of 2026-12-26):
1. Build, test and conformance of the first-party plugins with recorded fixtures, inside `make check`.
2. Android journeys: `make e2e-android` runs the journeys of bootstrap 7.21 on the connected tablet; the mock-store journeys (`features/plugin-mock-store/journey.feature`: install by link, sign in, search, buy with a credit, download, decrypt, library, plays) run on the local emulator with the mock store and its DNS responder on the Mac (task 6.4).
3. iOS journeys: `make e2e-ios` runs the same list on an iOS simulator of the Mac, with the mock store as plain Node, `/etc/hosts` mapping the store names to 127.0.0.1 and the development CA in the simulator keychain (task 6.7).

The LibriVox journey against the fixtures mode is not built (owner decision of 2026-12-24); the search, download and play journey of bootstrap 7.21 uses the bundled LibriVox plugin against a server inside the test.

### D12. Cross-change handoffs

Journeys need the search UI, download manager and host-side decryption from `add-search-and-downloads`; the journey tasks depend on `add-search-and-downloads/4.2` (its own end-to-end journey) and the dev-host tasks on its native engines (3.16, 3.17).

### D13. Author documentation: Markdown source, generated references, tested samples

- Location and build: guides are hand-written Markdown in `docs/plugins/guides/`, readable on GitHub as plain text; `docs/plugins/README.md` is the index. A small Node static generator in `packages/plugin_sdk/src/docs/` (markdown-it, no framework, no client-side JavaScript required) builds HTML to `packages/plugin_sdk/docs-dist/`, which is packed into the SDK npm package so documentation works offline (`golpo-plugin docs`).
- Single source of truth: `docs/plugins/reference/` (manifest, host API, entry points, errors, limits, permissions and trust levels) is generated, never hand-edited, from the manifest JSON schema, `types/host.d.ts`, `types/entry-points.d.ts` and `policy/limits.json` (TypeScript compiler API for the types). CI regenerates and fails on any diff. This replaces the weaker D3 name-mention check; D3's hand-authored types remain the source.
- Tested samples: every fenced block carries a mark (`run`, `typecheck` or `illustrative`). A tool extracts `run` and `typecheck` blocks into a temporary project and compiles them against the SDK types and executes `run` blocks and shell commands on the harness with fixtures. Worked examples are complete plugins under `docs/plugins/examples/<capability>/` (own manifest, tests, fixtures) included into the page by path, so the page cannot diverge from the tested file; the texts and combined guides include `plugins/gutenberg` and `plugins/org.golpo.mockstore` sources by path instead of copying.
- Coverage and lockstep: the coverage tool lists entry points, host members, manifest fields and error codes from the types and schema and searches the built pages; a lockstep check compares the pull request's changed paths (types, schema, `limits.json` versus `docs/plugins/`). Each guide front matter holds `targets: "1.0"`, compared with the SDK's target minor. Link checking covers internal anchors always and external links only when asked for by hand, so an outside outage never blocks a change.
- Style and accessibility: a lint (sentence length, passive voice heuristics, banned jargon list, glossary-first-use links) with a written style rule in `docs/plugins/STYLE.md`; accessibility is checked on the built HTML with axe-core through a headless browser in CI (headings, contrast in light and dark, alt text, 200% zoom and phone viewport).
- Dependencies on other changes: the texts guide includes the Gutenberg plugin from `add-companion-texts` and so is scheduled after it; the guide structure is otherwise independent. Task 1.15 (walkthrough runner and the SDK's first docs check) is subsumed by group 7; group 7 extends rather than duplicates it.
- Alternatives: a hosted documentation framework such as Docusaurus (heavy dependency tree, offline packaging is harder; rejected); hand-written reference pages (drift is silent; rejected); copying code into pages (rejected, included by path); blocking pull requests on external link health (rejected, flaky).

## Risks / Trade-offs

- [Harness drifts from the app's sandbox] -> shared limits file, engine version and global-allowlist checks, shared vectors, and a CI check that builds the wasm from the app's shim sources.
- [Dev host mapping becomes a hole in release builds] -> compile-time constant default false, a guardrail test that the release build's symbols and assets contain no development CA, no debug network security config and no host-mapping code, and a scenario ("Release build cannot reach it") that runs against a release-configured build.
- [Recorded LibriVox and Open Library fixtures go stale as the services change] -> `make record-fixtures` re-records them locally before a release and prints the differences; release builds do not depend on it.
- [LibriVox/archive.org terms and load] -> caps per call, caching, no bulk crawling, a descriptive plugin name in logs only; the plugin never downloads media itself, the host does.
- [Mock store scheme mistaken for real DRM support] -> explicit statements in README, `/about` and headers (spec), no format or protocol mimicry, and the plugin and docs describe it as a fixture.
- [Reference plugin proves less than a real store would] -> keep the mock's behaviours (token rotation, 429, expiry, corruption) close to what real stores do and record gaps found as Open Questions.
- [Public-domain status differs by country] -> LibriVox attribution text in details; no claim of legality beyond the catalogue's own statement.
- [Docs rot or become aspirational] -> samples run in CI, generated references, coverage and lockstep checks fail pull requests.
- [Texts guide blocked by the Gutenberg plugin] -> its task depends on that change by prose, not by a guessed number; other guides ship first.

## Migration Plan

New code, no data migration. Rollout order: SDK, then LibriVox and Open Library (bundled, replacing the fixture plugin), then mock store, then the reference plugin and the end-to-end job. Rollback: removing bundled plugins leaves the app on the fixture plugin from `add-plugin-runtime/5.5`; the mock store and reference plugin are not shipped, so removing them affects only developers and CI.

## Open Questions

- Resolved by the owner (2026-12-09): first-party packages are signed only by the owner (since 2026-12-26 on the owner's machine, not on a hosted service); Wi-Fi-only is a host setting, not a plugin one.
- Whether the SDK is published to the public npm registry or distributed from the repository for the first release.
