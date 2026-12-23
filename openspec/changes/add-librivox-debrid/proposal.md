# Proposal

## Why

The owner wants LibriVox downloads to be able to go through a debrid provider (TorBox or Premiumize) instead of straight from archive.org, using the listener's own provider account. Every LibriVox recording lives in an archive.org item, and every archive.org item publishes its own BitTorrent file (`https://archive.org/download/<item>/<item>_archive.torrent`). A debrid provider fetches that torrent on its servers and serves the files over HTTPS from its own CDN. The content is public domain and the torrent is the archive's own, so nothing here touches a third party's rights. Today the plugin has no settings and the plugin contract has no safe place for an API key: `docs/plugins/reference/manifest.md` says "There is no secret type: credentials use sign-in", and the security guide forbids tokens in settings. So the feature needs a small contract addition (a secret setting) as well as plugin and settings work.

## What Changes

- **Plugin contract, host API 1.1** (`packages/plugin_sdk/`, `packages/golpo_core/lib/src/plugins/`, `packages/golpo_plugin_host/`): a new manifest setting type `secret`. The host keeps its value in the platform keychain, never in the `plugin_settings` table, a backup, a log, a fixture or `host.settings.all()`. The plugin reads it with one new call, `host.settings.secret(key)`, and the host registers the value for log redaction when it hands it over. The host API minor goes from 1.0 to 1.1. Plugins that declare 1.0 keep working.
- **Download descriptor, also 1.1**: an optional `sha1` on each file (40 lower-case hex digits). The host checks it after the transfer, as it already checks `sha256`. archive.org publishes SHA-1 (and MD5) for every file but no SHA-256, so today the LibriVox plugin checks size only. With this, both routes are checked against archive.org's own checksums. `package:crypto` is already a dependency of `golpo_core`, so nothing new is added.
- **Waiting for a provider** (`packages/golpo_core/lib/acquisition/`, `app/lib/features/book_detail/`): when `getDownload` fails with `rate-limited` and a `retryAfterSeconds`, the download step asks again by itself on that schedule for up to 20 minutes. While it waits, the book screen shows "Preparing download" with a Cancel action. No contract change: `rate-limited` with `retryAfterSeconds` already means "call this entry point again after that many seconds".
- **Fixing a plugin's settings from a failed download**: for a plugin without the `account` capability, `auth-required` from `getDownload` or a refresh shows "Check this plugin's settings" with the action "Plugin settings" (it opens the plugin's detail screen), not "Sign in".
- **Settings screen** (`app/lib/features/plugins/detail/`): a secret row shows only "Not set" or "Set". It offers Set or Replace (a masked field, paste allowed, never pre-filled) and Remove. The stored value is never shown again.
- **LibriVox plugin** (`plugins/org.golpo.librivox/`, version 0.2.0, API 1.1): three settings, `downloadRoute` (enum: `direct`, `torbox`, `premiumize`, default `direct`), `torboxApiKey` (secret) and `premiumizeApiKey` (secret). With a debrid route the plugin chooses the same files as the direct route and takes their sizes and SHA-1 from archive.org's metadata. It hands the archive's `.torrent` to the provider, or finds the provider's existing copy, waits for it, and returns the provider's HTTPS links with an `expiresAt`. The manifest adds the provider API hosts and the CDN hosts found in the live probe (see design D5). The probe found that TorBox's download links carry the account's API key in the URL, and TorBox requires that. The TorBox route is therefore specified but held for the owner's decision (design D10, Open Question 0). The Premiumize route meets every rule.
- **Docs and conformance**: the manifest, host API and entry point references are regenerated. The security, source and settings guides explain secret settings. The manifest test vectors, the SDK harness and the conformance suite cover the new type and the `sha1` field.

## Capabilities

### New Capabilities
- `plugin-librivox-debrid`: the LibriVox download route setting, the TorBox and Premiumize flows, waiting for the provider, file choice and integrity, failure handling and key handling.

### Modified Capabilities
- `plugin-package`: the settings schema allows the `secret` type (owner decision needed, see design Open Questions).
- `plugin-host-api`: host API 1.1 adds `host.settings.secret` and the optional `sha1` on download files.
- `plugin-management`: the settings screen gets secret rows, the consent summary names secret settings, and removal wipes them.
- `downloads`: SHA-1 verification, automatic waiting on `rate-limited` from `getDownload`, and the settings fix for `auth-required` from a plugin without an account.

## Impact

- Code: `packages/plugin_sdk/` (schema, types, harness, vectors, docs generators), `packages/golpo_core/lib/src/plugins/` (manifest model, API compatibility, descriptor check), `packages/golpo_core/lib/src/downloads/` (verification), `packages/golpo_core/lib/acquisition/download_start.dart` (waiting), `packages/golpo_plugin_host/lib/src/services/` (settings service, secret store, redaction), `app/lib/features/plugins/` and `app/lib/features/book_detail/` (settings rows, preparing state), `plugins/org.golpo.librivox/`.
- Contract: host API 1.0 becomes 1.1 (additive). The LibriVox manifest moves to 1.1, so it needs a host that supports 1.1. Because it ships with the app, that is always the case.
- Data: secret values live in the keychain under a host-owned key per plugin and setting. There is no database schema change.
- Network: the LibriVox allowlist grows by the two API hosts and the CDN wildcards in design D5. The download engines' rules are unchanged.
- Dependencies: none added.

Out of scope:
- Real-Debrid, AllDebrid, Debrid-Link or any other provider. Torrents of anything other than the archive.org item the LibriVox record names. Magnet links that do not come from archive.org.
- OAuth sign-in to TorBox or Premiumize. Keys are typed or pasted. OAuth would need the `account` capability and a registered client id per provider.
- Streaming from the provider, playing the provider's copy without downloading it, and using the provider's zip links.
- Choosing a bitrate or format other than what the direct route downloads today (the 64 kbps MP3s).
- Silent fallback to archive.org when a provider fails.
- Deleting the provider's copy after the download. The plugin leaves it in the listener's provider account (design D7).
- Any change to the download engines' transport rules: HTTPS only, default port, allowlist on every hop, public addresses, at most 5 redirects, descriptor headers only to their own host.
