# Proposal

## Why

Golpo's catalogue search, downloads and store accounts all come from plugins, so the plugin runtime is the trust boundary of the product: third-party JavaScript will run on users' phones with access to their store tokens. It has to exist, and be provably contained, before search, downloads or any reference plugin can be built on top of it.

## What Changes

- Define the plugin package format: a JSON manifest (identity, API version, capabilities, permissions, settings schema), a single JavaScript bundle, a content hash and an ed25519 publisher signature, plus API-version negotiation and precise validation errors.
- Add an embedded QuickJS sandbox in `packages/golpo_plugin_host/` that runs each plugin in its own isolated context off the UI isolate, with CPU, memory, call-duration and output-size limits, crash and timeout containment, a deterministic lifecycle, and per-plugin structured logs with secret redaction.
- Define the versioned, capability-gated host API that plugins can call (allowlisted `fetch`, private key-value storage, private secure storage, host-mediated sign-in web flow, settings, logging) and the plugin entry-point contracts per capability (search, details, account, host-confirmed acquisition, download descriptors with optional content-key descriptors for host-side standard decryption, metadata lookup, progress sync, and the `texts` capability: `searchTexts` and `getTextDownload` for finding and providing companion ebook files as single-file descriptors with no content key), with a shared error taxonomy.
- Add plugin management: bundled first-party plugins, plus install, in both editions, from a package URL, GitHub repository, manifest link, QR code or file; pre-install permission summary including sign-in domains; signature and hash verification; two trust levels (first-party and unverified, with publisher-key pinning); same-id installs handled as updates; enable/disable; update with permission-diff re-consent; a shipped revocation list; removal with data wipe; per-plugin settings and account screens following the mockups; credit-balance monitoring; handling of unsupported API versions; and, in the store edition, bundled plugins that are only offered until the listener installs them.
- Host API 1.0 also covers: `host.auth` only for account plugins, with a per-flavour `host.auth.callbackUrl`; optional `sampleUrl` and `sizeBytes` on details; the confirmation token as a parameter of `acquire`; and plugin-set User-Agent pass-through.

Out of scope:
- The unified search UI and the download manager, including file writing, resume and host-side decryption of downloaded files (change `add-search-and-downloads`). This change defines the descriptors those components consume, including the text descriptor.
- The companion-text linking flows, the reader and chapter matching (change `add-companion-texts`), which consumes the `texts` entry points defined here.
- The concrete plugins (LibriVox, Open Library, the Audible-style reference plugin), the mock store and the author SDK / pack-and-sign CLI (change `add-reference-plugins`).
- Any real Audible integration and any DRM circumvention. Content keys are only ever delivered by a store the user is entitled to, through the plugin, to host-implemented standard ciphers.
- A plugin registry, verified publishers and registry updates: deferred to a later change (see design D18). v1 has no registry client.
- Native code in plugins, plugin-to-plugin calls, and plugins that render their own UI.

## Capabilities

### New Capabilities
- `plugin-package`: the on-disk and over-the-wire plugin format, its manifest, integrity hash and publisher signature, API-version compatibility and validation errors.
- `plugin-sandbox`: isolated execution of plugin JavaScript, resource limits, fault containment, lifecycle and per-plugin logging.
- `plugin-host-api`: the versioned host services a plugin may call, the entry points a plugin implements per capability, and the shared error taxonomy.
- `plugin-management`: how users discover, verify, install, configure, update, disable and remove plugins, and how trust and store-policy modes constrain that.

### Modified Capabilities

None.

## Impact

- New package `packages/golpo_plugin_host/` (QuickJS FFI binding, worker isolate, host API, verification) and new domain types in `packages/golpo_core/` (manifest, descriptors, errors, trust).
- New UI in `app/` under Settings: plugin list, plugin detail, install consent sheet, permission-diff sheet, sign-in web view.
- New Gherkin features under `features/plugin-package/`, `features/plugin-sandbox/`, `features/plugin-host-api/`, `features/plugin-management/`, and hostile test plugins as fixtures in `packages/golpo_plugin_host/test/fixtures/`.
- New native dependencies: QuickJS (vendored C sources built through Dart FFI for iOS and Android), a WebView for sign-in, the platform keychain/keystore, an ed25519 and SHA-256 implementation.
- Consumers: `add-search-and-downloads` consumes the search/details/acquire/getDownload contracts and the error taxonomy; `add-companion-texts` consumes the `searchTexts`/`getTextDownload` contracts; `add-reference-plugins` consumes the manifest format, host API and signing scheme.
- Depends on `bootstrap-foundation` (toolchain, app shell, BDD harness, CI) and on `add-library` / `add-playback` only for the progress-sync and metadata hand-off points.
