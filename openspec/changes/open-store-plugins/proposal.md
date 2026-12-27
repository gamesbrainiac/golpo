# Proposal

## Why

The owner decided on 2026-12-26 (`openspec/config.yaml`, "Owner decision of 2026-12-26 (late evening)"): "The store version will be just like the open version allowing you to install any plugin at your own risk, but does not come with plugins installed, and allows the user the option to install what are now built-in plugins in settings." The code, specs, guards and documents still describe the old store edition, which installs the bundled plugins only and has the other install routes compiled out. This change plans the new one.

## What Changes

- **The store edition installs any plugin**, from a link, a repository, a manifest or a file, with the same checks, consent screen, unverified warning and risk tick as the open edition. The restrictions of App Store-safe mode are removed from the plugin host and the app.
- **The store edition starts with no plugin.** Settings, Plugins offers LibriVox and Open Library as "Plugins from Golpo", with a name, one sentence and an Install button. Each install shows the consent screen. The packages stay inside the app, so no download is needed.
- **An app update changes nothing for someone who already uses the store edition**: installed plugins, settings and keys stay; nothing new is installed.
- **Search and the empty library say how to get a plugin** when none is installed.
- **What stays different in the store edition** is distribution only: no own update check, no link to the releases page, no AltStore text, its own app id, name, icon and sign-in callback address.
- **One edition constant.** `GOLPO_STORE_SAFE` goes away, because nothing would be "safe mode" any more; `GOLPO_FLAVOUR` remains.
- **Two protections are added in both editions**, because a first start without plugins makes both cases reachable: nobody but Golpo can publish a plugin under the id of a Golpo plugin, and a new install never finds secrets left by an earlier one.
- **A "Report a problem with this plugin" button** in both editions opens Golpo's public GitHub issues page with the plugin's name and version (owner decision of 2026-12-27).
- **Project Gutenberg is in no finished version**, by a fixed rule (owner decision of 2026-12-27). It stays in the repository and in development builds as an example.
- **The guard, the parity run and the store-only tests** prove the new rule: both editions contain the warning, all safety tests run against both, and the store edition still holds no updater and no releases address.
- **Documents** for listeners, plugin authors and store review say the new thing.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `plugin-management`: App Store-safe mode is removed; offered plugins, first start, update, reinstall, backup, reserved ids, leftover secrets and reporting a plugin are specified.
- `plugin-package`: unsigned and unpacked packages are accepted in both editions.
- `build-flavours`: one constant, what the flavour decides, what parity and the guard prove.
- `plugin-librivox`, `plugin-open-library`, `plugin-gutenberg`: seeded in the open edition, offered in the store edition; Gutenberg in development builds only.
- `plugin-author-docs`: the publishing guide says that both editions install plugins.
- `unified-search`, `library-organization`: what the empty screens say without a plugin.

## Impact

- Code: `packages/golpo_plugin_host/lib/src/` (`policy.dart`, `plugin_host.dart`, `install/`, `trust/`, `services/sign_in_callback.dart`), `packages/golpo_core/lib/src/plugins/package_error.dart`, `app/lib/features/plugins/`, `app/lib/features/search/`, `app/lib/features/library/`, `app/lib/flavour/`, `app/android/app/build.gradle.kts`, `packages/plugin_sdk/src/`, `plugins/org.golpo.gutenberg/`.
- Tools: `tools/lib/flavour.sh`, `tools/test.sh`, `tools/bundle-plugins.sh`, `tools/release/guard/`, `tools/flavour-parity/`, the build scripts and their tests.
- Data: no database schema change. No dependency added. No change to the plugin contract or the host API version.
- Store review: a higher risk of a refusal by Apple, which the owner was told of. Design D9 has the current texts.
- Open tasks of `add-open-distribution`: design D11.

Out of scope:
- Any change to the sandbox, permissions, consent, trust levels, update rules, revocation or spend confirmation.
- A plugin registry, a directory of plugins by others, or a QR scanner (no camera package is chosen; neither edition has one).
- Removing the built-in plugins from the open edition, or asking consent for them there.
- Submitting to a store, store listings and screenshots.
- Reporting a plugin to anyone but Golpo, or without a GitHub account.
- A newer Project Gutenberg catalogue; it stays the frozen copy.
