# Proposal

## Why

With the library, playback and plugin runtime in place, Golpo still cannot find a book it does not already have or get one onto the device. Search across the library and every plugin, the spend-safe path from a catalogue result to an owned book, and a download manager that survives flaky networks, app restarts and expiring links are what turn the plugin system into the product's headline feature: finding an audiobook and listening to it offline.

## What Changes

- Add the Search tab: one box that queries the local library and every enabled search plugin concurrently, shows results grouped by source with availability badges, filter chips, per-source loading, error and sign-in states that never block other sources, debounced and cancellable queries, per-source pagination, recent searches, sections for `texts`-capability plugins marked "Free text" and an offline mode that falls back to the library.
- Add the book detail screen for plugin results only (library audiobooks get their own detail mode in `add-companion-texts`) (cover, people, length, chapters, size, credit balance, sample, description) and the acquisition flow: host-owned confirmation before any credit is spent (no setting skips it; money purchases are unsupported), single-use confirmation tokens, handling of not-entitled, auth-required, insufficient-credit and already-owned outcomes, sign-in hand-off, automatic download start after acquisition, and an audit record of every attempt.
- Add the download manager and Downloads tab: a persistent queue with a concurrency limit, pause, resume, cancel and retry, resumable HTTP range transfers, checksum verification, host-side decryption from the descriptor's content key, descriptor refresh when links expire, Wi-Fi-only and per-plugin network policy, iOS and Android background transfer, an Android progress notification, an iOS Live Activity and Dynamic Island, finished and needs-attention notifications with per-type switches, a download `kind` (audiobook or text) with a hand-off registry, survival of restart and process death, storage checks, partial-file cleanup, hand-off of finished books to the library with a caller-assigned book id, an idempotency key and the source recorded, play-while-downloading, and a storage summary.
- Consume, without changing, the plugin contracts from `add-plugin-runtime` (search, getDetails, signIn, getAccount, acquire, getDownload, descriptors, error taxonomy, `SpendConfirmation`), the library entry point `ImportService.addCompletedDownload` from `add-library`, and the `BookSource` completeness stream from `add-playback`.

Out of scope:
- The plugin runtime, sandbox, host API definitions, plugin install and management screens (change `add-plugin-runtime`).
- Concrete plugins, the Audible-style reference plugin and the mock store (change `add-reference-plugins`); this change tests against fake plugins only.
- Library storage, import pipeline internals and the player (changes `add-library`, `add-playback`).
- Progress sync, metadata lookup and any DRM circumvention. Only host-implemented standard ciphers with keys delivered by an entitled store are decrypted.
- Server-side search, recommendations, wishlists, series browsing and push notifications about new releases.

## Capabilities

### New Capabilities
- `unified-search`: the Search tab, concurrent multi-source querying, grouped results, filters, badges, per-source states, pagination, recent searches, library de-duplication hints, offline behaviour and accessibility.
- `book-acquisition`: the plugin book detail screen and the host-confirmed path from a result to an owned book, including account hand-off, error outcomes, automatic download start and the acquisition audit record.
- `downloads`: the download manager and Downloads tab, covering queueing, transfer, verification, decryption, network and storage policy, background and restart survival, library hand-off, play-while-downloading and storage management.
- `search-to-listen`: the whole journey from a search to listening, run with fake plugins and the fake range server; it collects what the three capabilities above decide and adds no behaviour.

### Modified Capabilities

None.

## Impact

- New pure Dart logic in `packages/golpo_core/lib/src/search/`, `lib/src/acquisition/` and `lib/src/downloads/` (coordinator, policies, download state machine, stores, decryptor), new Drift tables (`recent_searches`, `acquisition_attempts`, `downloads`, `download_files`) registered with the library migration list.
- New gateway-facing adapters in `packages/golpo_plugin_host/lib/src/gateway/` only where the plugin host must expose cancellation or descriptor refresh to the manager.
- New UI in `app/lib/features/search/`, `app/lib/features/book_detail/` and `app/lib/features/downloads/`, and native transfer glue in `app/lib/platform/downloads/` with iOS (`app/ios/`, background URLSession, notifications, ActivityKit extension) and Android (`app/android/`, WorkManager foreground service, notification channels) configuration.
- New Gherkin features under `features/unified-search/`, `features/book-acquisition/` and `features/downloads/`, and fake plugins as fixtures in `packages/golpo_core/test/fixtures/fake_plugins/`.
- Depends on `bootstrap-foundation` (BDD harness, shell tabs), `add-library` (repository, `addCompletedDownload`), `add-playback` (`BookSource`, play-while-downloading) and `add-plugin-runtime` (gateway, descriptors, `SpendConfirmation`, account orchestration, secure storage). `add-reference-plugins` depends on this change for end-to-end journeys.
