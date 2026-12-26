# Proposal

## Why

`add-plugin-runtime` defines the plugin format, sandbox and host API, but nothing yet proves they work end to end. Golpo needs real first-party plugins so the app is useful on day one (free LibriVox audiobooks, Open Library metadata), an author kit so others can build plugins, and a store-like reference that proves the API can express an Audible-style flow (account, credits, credit acquisition, protected download with key delivery) without any real Audible integration or DRM circumvention.

## What Changes

- Add the plugin author kit in `packages/plugin_sdk/`: TypeScript types for the host API and entry points, a project template, a local test harness (same QuickJS engine, mock host, recorded HTTP fixtures, permission enforcement identical to the app), a per-capability conformance suite, a CLI to bundle, validate, pack, sign and verify, and a tested walkthrough. The full author documentation is its own capability, `plugin-author-docs`.
- Add `plugin-author-docs`: clear, in-depth documentation for every kind of plugin under `docs/plugins/`: a getting-started tutorial, one guide per capability (search, source, account, metadata, progress-sync, texts), a combined store-style guide, generated reference pages, security, packaging and troubleshooting guidance, and CI checks (tested samples, coverage, links, lockstep with the API, style, accessibility) shipped offline inside the SDK package.
- Add a manual signing pipeline on CircleCI, started only by the owner (a pipeline parameter plus an approval job, with the first-party key in a CircleCI context restricted to the owner), that signs the first-party packages with the owner's first-party key.
- Add `plugin-librivox`: a bundled, enabled-by-default, account-less plugin for the public LibriVox API (search, details, free per-chapter MP3 download descriptors).
- Add `plugin-open-library`: a bundled metadata-only plugin for the Open Library API (search, metadata and cover lookup used to enrich imported books).
- Add `mock-store`: a small service we own, built and run with podman locally (CI runs it as plain Node), imitating a commercial audiobook store (catalogue, OAuth-style sign-in, token refresh, credits, credit-only acquisition, owned library, entitlements, encrypted downloads with a per-purchase AES key from a licence endpoint, expiring URLs, samples, fault injection), reachable from development builds through every host network path (plugin fetch, package fetcher, native download engines, sign-in browser). It implements our own scheme and no third party's DRM.
- Add `plugin-mock-store`: the reference Audible-style plugin against the mock store, exercising account, credits, host-confirmed acquisition, `contentKey` descriptors and token refresh. Not bundled in release builds; installed by link from the mock store's package endpoint in open-flavour development builds and CI, as an unverified plugin.
- Add an end-to-end CI group on CircleCI that starts the mock store as plain Node (podman is for local runs only) and runs the full journey (install plugin, sign in, search, buy with a credit, download, decrypt, library, play) on the iOS simulator on CircleCI's macOS executor. The Android emulator run is local only (no emulator in CI). The offline LibriVox journey on the emulator is not built; the LibriVox plugin is covered by its recorded tests and the owner's device runs.

Out of scope:
- Translating the documentation into other languages, a hosted documentation website with search or versioned archives, and video tutorials. The static build is hosted by whoever publishes the repository; hosting is not specified here.
- Any real Audible, Libro.fm, or other commercial store integration, and any DRM circumvention or decryption of third-party formats. Only our own mock scheme with standard AES is used.
- The plugin runtime, host API, signing scheme, trust model and management UI themselves (change `add-plugin-runtime`); this change consumes them and does not alter their contracts; it only adds the development-only host mapping (design D9), compiled out of release builds.
- The unified search UI, download manager, file writing, resume and host-side decryption code (change `add-search-and-downloads`); this change supplies the plugins and the mock server those features are tested against.
- Any plugin registry (deferred by the owner; see add-plugin-runtime design D18), publisher onboarding, and hosting the mock store anywhere other than developer machines and CI.
- A production-grade store backend, real payment processing, and iOS/Android native code in any plugin.

## Capabilities

### New Capabilities
- `plugin-sdk`: author-facing types, template, test harness, conformance suite and pack/sign CLI.
- `plugin-author-docs`: author documentation for all plugin capabilities, generated references and the checks that keep it correct.
- `plugin-librivox`: the first-party LibriVox search and free-download plugin.
- `plugin-open-library`: the first-party Open Library metadata plugin.
- `mock-store`: the podman-run mock audiobook store service with its own encryption and licence scheme and fault injection.
- `plugin-mock-store`: the reference store plugin proving account, credit acquisition and protected-download flows.

### Modified Capabilities

None.

## Impact

- New `docs/plugins/` (documentation source), `packages/plugin_sdk/` (TypeScript, Node-based CLI and harness), new `plugins/org.golpo.librivox/`, `plugins/org.golpo.openlibrary/`, `plugins/org.golpo.mockstore/`, and new `tools/mock-store/` (service, `Containerfile`, kube YAML, seed data).
- Fills the bundled-plugin seam in `add-plugin-runtime` (task 5.5, fixture plugin replaced by the real LibriVox and Open Library packages) and adds CircleCI jobs that run the mock store.
- New Gherkin features under `features/plugin-sdk/`, `features/plugin-author-docs/`, `features/plugin-librivox/`, `features/plugin-open-library/`, `features/mock-store/` and `features/plugin-mock-store/` (the latter two also hold the end-to-end journeys).
- Depends on `add-plugin-runtime` (manifest, host API, signing, bundled seeding) and on `add-search-and-downloads` (search UI, download manager, host-side decryption) for the end-to-end group.
- The `texts` guide uses the Project Gutenberg plugin from change `add-companion-texts`; that guide's task is scheduled only after the plugin exists.
