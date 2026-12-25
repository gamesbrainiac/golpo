# Proposal

## Why

The owner wants LibriVox downloads to be able to go through a debrid provider, TorBox or Premiumize, instead of straight from archive.org, using the listener's own provider account. Every LibriVox recording lives in an archive.org item, and every archive.org item publishes its own BitTorrent file (`https://archive.org/download/<item>/<item>_archive.torrent`). A debrid provider fetches that torrent on its servers and serves the files over HTTPS from its own download hosts. The content is public domain and the torrent is the archive's own. The plugin contract today has no safe place for an API key: secret-typed settings were not allowed, and setting values are stored in the database and returned by `host.settings.all()`. So the feature needs one small contract addition as well as plugin, host and settings work. The owner's decisions of 2026-12-23 (`openspec/config.yaml`) fix the open points.

## What Changes

- **Plugin contract, host API 1.1** (`packages/plugin_sdk/`, `packages/golpo_core/lib/src/plugins/`, `packages/golpo_plugin_host/`): a new manifest setting type, `secret`. The host keeps its value in the platform keychain, never in the `plugin_settings` table, a backup, a log, a fixture or `host.settings.all()`. The plugin reads it with one new call, `host.settings.secret(key)`, and the host registers the value for log redaction when it hands it over. Plugins that declare 1.0 keep working. Nothing else changes in the contract: downloads stay verified by size only.
- **Waiting for a provider** (`packages/golpo_core/lib/acquisition/`, `app/lib/features/book_detail/`): `getDownload` can fail with `rate-limited` and a `retryAfterSeconds`. When that happens, the download step shows "Preparing download" and asks again by itself, for up to 30 minutes. It then offers "Try again" and "Plugin settings".
- **Fixes for a plugin without an account**: `auth-required` and `not-entitled` from `getDownload` show host text with "Plugin settings", which opens the plugin's detail screen, and "Try again". They no longer show "Sign in".
- **Files whose address carries a secret** (`packages/golpo_core/lib/src/downloads/`, `packages/golpo_plugin_host/lib/src/gateway/`): a descriptor URL that contains a registered secret is transferred with its allowlist narrowed to its own registrable domain, so a redirect cannot carry it to another host. Tests prove that such URLs are deleted from memory and from the Android request store at hand-off, cancel, failure and plugin removal. They also prove that no engine log, activity log, Downloads screen text or backup ever shows their query values.
- **A route change mid-download**: when a refresh moves a file to a different registrable domain, the manager restarts that file from byte 0, so no file is stitched from two servers.
- **Settings screen** (`app/lib/features/plugins/detail/`): a secret row shows only "Not set" or "Set". It offers Set or Replace (a masked field, paste allowed, never pre-filled) and Remove. The consent screen lists "Keys you can enter".
- **LibriVox plugin** (`plugins/org.golpo.librivox/`, version 0.2.0, API 1.1): three settings, `downloadRoute` (`direct`, `torbox`, `premiumize`, default `direct`), `torboxApiKey` and `premiumizeApiKey`. With a provider route, the plugin chooses the same files and sizes as the direct route from archive.org's metadata. It hands the archive's `.torrent` to the provider, or finds the provider's existing copy, waits for it, and returns the provider's links. New hosts: `api.torbox.app`, `www.premiumize.me`, `*.energycdn.com`, and `*.<region>.tb-cdn.st` for each TorBox region (`weur` seen).
- **TorBox key in download links**: TorBox's download links carry the API key as `token`, and its download hosts refuse links without it. The owner accepted this. The key goes only to TorBox's API and download hosts, and never to a log, backup, fixture, error message or export.
- **Preparing downloads in Downloads** (owner request of 2026-12-25, design D15): host API 1.2 lets a still-preparing `getDownload` answer carry a validated `preparing` detail (the provider's name, which must be one of the plugin's own manifest option labels, a progress fraction and a stage). A preparing download is a persisted Downloads entry ("Sent to Premiumize. Preparing: 42%") that survives leaving the book screen and a restart, with no schema change. A plugin without an account that answers `not-entitled` reason `not-found` shows "This title is not available from <plugin name> right now." with no settings button.
- **Docs and conformance**: generated references, the security and source guides, manifest vectors, the SDK harness and the conformance suite cover the secret type.

## Capabilities

### New Capabilities
- `plugin-librivox-debrid`: the route setting, the TorBox and Premiumize flows, waiting for the provider, file choice and size checks, failure handling, and key handling.

### Modified Capabilities
- `plugin-package`: the settings schema allows the `secret` type.
- `plugin-host-api`: host API 1.1 adds `host.settings.secret`.
- `plugin-management`: secret rows, consent, and removal wipes secrets.
- `downloads`: preparing, the non-account fixes, secret-bearing URLs (narrowed redirects, deletion, no logging), and the restart from 0 on a domain change at refresh.

## Impact

- Code: `packages/plugin_sdk/`, `packages/golpo_core/lib/src/plugins/`, `packages/golpo_core/lib/src/downloads/`, `packages/golpo_core/lib/acquisition/download_start.dart`, `packages/golpo_plugin_host/lib/src/services/` and `gateway/`, `app/lib/features/plugins/`, `app/lib/features/book_detail/`, `app/lib/features/downloads/`, `plugins/org.golpo.librivox/`. Android and iOS engine code is unchanged; their tests gain sentinel checks.
- Contract: host API 1.0 becomes 1.1, then 1.2 (both additive).
- Data: secret values in the keychain. No database schema change.
- Dependencies: none added.

Out of scope:
- Other providers, OAuth sign-in, streaming, zip links, other bitrates.
- Any checksum other than size (owner decision: size only).
- Silent fallback to archive.org, and a one-tap "Download directly instead" (owner decision: "Plugin settings").
- Deleting the provider's copy after the download.
- Loosening the download engines' rules or the one-label wildcard rule.
