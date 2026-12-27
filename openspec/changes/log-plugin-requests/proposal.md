# Proposal

## Why

The host records nothing about the requests a plugin makes. The scenario "Host fetch logging omits authorization" exists, but its test writes the entry itself; no code of the fetch service, the redirect handling or the transfers writes one. When a plugin does not work, its author sees a short error code and has to guess the address, the answer and the cause. The owner's request of 2026-12-27: "verbose logging of any URL requests or any network requests any plugin sends out. So that when a plugin does not work like it should, there is a detailed log that the developer can learn from."

## What Changes

- **Host** (`packages/golpo_plugin_host/`): one entry for every request made for a plugin: `host.fetch`, each redirect hop, sign-in exchanges, covers, samples, audiobook and text downloads, and requests refused before they were sent. It says what was asked, what came back, how long it took and, on failure, the exact cause.
- **Detailed log**: a switch per plugin, off at first, that adds headers and the beginning of text bodies.
- **App** (`app/lib/features/plugins/log/`): the activity log shows requests, can be narrowed to them, opens one entry in full and exports everything.
- **SDK and docs** (`packages/plugin_sdk/`, `docs/plugins/`): the test harness records the same entries, and the guides show how to read them.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `plugin-sandbox`: request entries, their limits and what they never contain.
- `plugin-management`: the activity log screen and the switch.
- `plugin-sdk`: request entries in the harness.

## Out of scope

- Sending a log anywhere. It stays on the device until the user exports it.
- Letting a plugin read its log.
- Requests the app makes for itself, such as the update check.
- Publishing the SDK or the documentation site.

## Impact

- No new dependency and no change for existing plugins.
- The plugin API version does not change.
