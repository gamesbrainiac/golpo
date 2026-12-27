# Proposal

## Why

A plugin may reach only the hosts its manifest lists. Many services hand out download links on servers nobody can list in advance: a CDN picks a machine, and its name or even its domain changes from one link to the next. Those downloads fail with `domain-not-allowed`, and each new host needs a new plugin version. The owner's decision of 2026-12-27 (`openspec/config.yaml`): "Give the option in plugins to make requests to any URL. Currently, there are many issues with plugins generating download links to weird CDN hosts. Update the app, SDK and documentation to reflect this."

## What Changes

- **Manifest, plugin API 1.3** (`packages/golpo_core/lib/src/plugins/`, `packages/plugin_sdk/`): the entry `"*"` in `permissions.network` means any public website. It may stand alone or beside named hosts. A manifest that declares it with an `apiVersion` below 1.3 is refused with a message naming 1.3. Every other entry form keeps its meaning, and every existing plugin works unchanged.
- **Everything the list gates** follows it: `host.fetch`, every redirect hop, `getDownload` and `getTextDownload` files, covers, enrichment covers and samples (`packages/golpo_plugin_host/`, `packages/golpo_core/lib/src/downloads/`, `app/android/`, `app/ios/`).
- **The safety rules stay for every plugin**: HTTPS on port 443, no user info, no IP literal, no local, special-use or single-label name, every resolved address public, at most 5 redirects, credentials dropped on a redirect to another host. Until now the list kept out most local names by itself; the matcher now checks the name.
- **Consent** (`app/lib/features/plugins/`): the install, update and detail screens say plainly that the plugin can contact any website. An update that adds `"*"` asks again.
- **Documentation**: the plugin author pages, the skill for agents and `docs/downloads.md`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `plugin-package`: the `"*"` entry and its API version.
- `plugin-host-api`: fetches, covers and samples of a plugin with `"*"`.
- `plugin-management`: what the consent, update and detail screens say.
- `downloads`: transfers of a plugin with `"*"`.
- `plugin-sdk`: validation and the mock host.

## Out of scope

- The plugins built into the app, except LibriVox: it declares `"*"` for the download links of TorBox and Premiumize only (owner, 2026-12-27; NET-102, change `add-librivox-debrid` D8 and D11).
- Plain HTTP, other ports, IP addresses and hosts on the user's own network.
- Sign-in domains, which always name hosts.
- Publishing the SDK or the documentation site.
- Any database schema change.

## Impact

- `hostSupportedApi` becomes 1.3. An app that supports only 1.2 refuses a 1.3 plugin with the existing "needs a newer Golpo" message.
- No new dependency, no schema change, no change to a signed package that exists today.
