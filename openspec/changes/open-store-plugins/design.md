# Design

## Context

Today `golpoStoreSafe` (`packages/golpo_plugin_host/lib/src/policy.dart`, from the build define `GOLPO_STORE_SAFE`) does two jobs. It gates plugin installs, and it stands in for "this is the store edition" in places that have nothing to do with plugins. The owner's decision removes the first job. `add-plugin-runtime` D10 and D11 and `add-open-distribution` D1 describe the old rule.

Golpo has not been published in a store, so the only "existing store installations" today are test builds. The update rules below are written for the day after a first release.

### Owner decisions and planning assumptions

Owner decision, verbatim: "The store version will be just like the open version allowing you to install any plugin at your own risk, but does not come with plugins installed, and allows the user the option to install what are now built-in plugins in settings."

The following are ASSUMPTIONS. The lead told the owner about them with "unless you object"; the owner has not answered. They are not owner decisions.

- **A1.** The offered plugins (LibriVox and Open Library, D14) stay inside the app package, so installing one needs no download.
- **A2.** Someone who already uses the store edition keeps the installed plugins and their settings when the app updates.

If A1 falls, D3, D4 and D9 change (a download and a hosting place are needed, and Apple's rules on downloaded code then cover our own plugins too). If A2 falls, only D5 changes.

## Goals / Non-Goals

**Goals:** one install path for both editions; a first start that explains itself; no loss for existing users; proof that no protection got weaker; a truthful record of the review position.

**Non-Goals:** see "Out of scope" in the proposal.

## Decisions

### D1. The edition constant: `GOLPO_FLAVOUR` stays, `GOLPO_STORE_SAFE` goes

One constant is right, but not this one. Every remaining difference is about distribution, and `GOLPO_FLAVOUR` already says that. Keeping a constant named "store safe" that makes nothing safe would invite a later reader to trust it. The app owns the flavour (`app/lib/flavour/flavour.dart`) and passes what the host needs as constructor arguments, so the pure Dart host package knows no edition at all.

Every use, and what happens to it:

| Use | Where | Outcome |
|---|---|---|
| The constant, `resolveStoreSafe` | `golpo_plugin_host/lib/src/policy.dart` | goes (task 4.3) |
| `isInstallSourceAllowed` | `install/store_policy.dart` | goes, file deleted |
| `isTrustAllowed` | `trust/first_party_keys.dart` | goes; the offered route checks first-party itself (D3) |
| Installer, updater, unpacked validator (`storeSafe` parameter) | `install/installer.dart`, `install/update.dart`, `install/unpacked_validation.dart` | parameter goes |
| "Compiled out" guards | `install/unpacked_source.dart`, `manifest_link.dart`, `manifest_file.dart`, `repo_resolver.dart`, `link_updates.dart` | go: both editions install and check plugin updates |
| Refusals `SourceNotAllowed`, `TrustNotAllowed`, `UpdateCheckSkip.notInThisBuild`, error `package.unpacked-disabled` | `install/install_outcome.dart`, `golpo_core` `package_error.dart`, SDK, vectors | go: nothing can produce them |
| `PluginHost(storeSafe:)` | `plugin_host.dart`, `app/.../host/plugin_host_providers.dart` | changes meaning: becomes `bundledPlugins: seed` or `offer` (D3) |
| **Sign-in callback scheme** | `services/sign_in_callback.dart` `SignInFlavour.current` | stays different, changes source: the app passes it, a required argument with no default |
| **Android callback scheme** | `app/android/app/build.gradle.kts` `golpoCallbackScheme`, manifest placeholder | stays different, reads `GOLPO_FLAVOUR` |
| Port and provider `storeSafe` | `app/.../providers/plugin_host_port.dart`, `plugin_providers.dart`, `host/host_plugin_port.dart` | changes meaning: "are the bundled plugins offered or built in", used for the wording and buttons of D4 only |
| Install controls and source factories | `app/.../add/install_source_controls.dart`, `install_sources.dart`, `add_plugin_screen.dart` | gates go |
| Plugin update checker | `plugin_host_port.dart` `checkerFor` | gate goes: these are updates of plugins, not of the app |
| Own update check of the app | `app/lib/features/updates/update_check_policy.dart` | stays absent from the store edition, reads the flavour only |
| Releases link, AltStore text, installer line | `app/lib/features/settings/about/install_source_text.dart` | stays absent, reads the flavour only |
| Backup wording | `app/lib/features/settings/backup/backup_text.dart` | stays, reads the flavour only |
| Agreement check of the defines | `app/lib/flavour/flavour.dart` | stays, one rule fewer: a releases repository only with `open`, unknown names refused |
| Third-party notices per edition | `app/lib/licences/third_party_notices.dart` | unchanged (reads the flavour already) |

The callback scheme is the trap in this table. If the define went away and `build.gradle.kts` still read it, the store build would register the open edition's scheme and every sign-in in a store build would hang. Task 4.2 changes Dart and Gradle in one commit, and `app/test/features/plugins/sign_in/sign_in_source_test.dart` compares them.

Google Play forbids an app to update itself outside Play (D9), and Apple's 2.3.10 says not to name "alternative app marketplaces" in an app. So the distribution differences are needed whatever happens to plugins.

Alternatives: keep `GOLPO_STORE_SAFE` and only change its comment (rejected, a misleading name in many files); read `GOLPO_FLAVOUR` in the host package too (rejected, a second reader of one define).

### D2. One install path, removed in one step that can be undone

Tasks 3.2 and 3.3 remove the gates. Each is one commit that only deletes conditions and the tests of the refusals. They come after the offered plugins work, so `main` is never in a state in which the store edition has no way to a plugin. If the owner later wants a restricted version for one store, reverting these two commits brings the gates back. No dormant switch is kept: Apple's 2.5.19 forbids "hidden, dormant, or undocumented features", and an unused restricted mode would rot untested.

The commits may not edit an assertion of any protection test listed in D7. Removing a `storeSafe:` argument is the only allowed edit there.

### D3. Seed or offer

`BundledPluginSeeder` (`packages/golpo_plugin_host/lib/src/install/bundled_plugins.dart`) gets a mode, given by the app:

- `seed` (open edition): exactly today's behaviour.
- `offer` (store edition): at start it handles only bundled plugins that are installed, and brings them to a newer bundled version under the update rules. It installs nothing.

A new host call, `installOffered(pluginId, consent)`, installs one bundled package in either mode. It uses `BundledPluginSource` and the normal installer. Before the caller's consent hook runs, it refuses a package that is not first-party or whose id or version differs from the entry, as `_one` does today. It never accepts on the user's behalf.

The marker table `plugin_bundled_seeded` stays and keeps being written. The store edition does not read it, so "never installed" and "removed" look the same there: "Not installed".

`app/assets/plugins/index.json` gains `name` and `description` per entry, copied by `tools/bundle-plugins.sh` from each plugin's manifest. Today a bundled plugin that is not installed is shown by its id, `org.golpo.librivox`, which was rare and would now be the first thing a new user sees. The text is display only; the consent screen shows the verified manifest.

Alternative: seed the plugins disabled. Rejected: the owner said "does not come with plugins installed".

### D4. First start and Settings

The permission screen before installing one of the three: **yes, always, in the store edition**. Reasons: the owner said the same rules apply; it is the only place that says, before the install, which web sites a plugin contacts, or that it can contact any; one install path is easier to trust and test than two; and Apple's 4.7.3 asks for consent before data or permissions are shared with offered software. The cost is one tap. It has the "Golpo" badge, and no unverified warning and no risk tick, as today for a first-party package.

What each screen says in a store edition with no plugin:

- **Library**: "Your library is empty. Add audiobooks from your device, or add a plugin to find books online." Buttons "Import audiobooks" (first) and "Add a plugin".
- **Search**, empty field: "Search looks in your library. Add a plugin to search catalogues too." Button "Add a plugin". After a query the existing note "Add a plugin to search catalogues" stays.
- **Settings, Plugins**: "No plugins installed", then "Plugins from Golpo" with the offered entries, then "Add plugin".
- **Add plugin**: "Plugins from Golpo" with an Install button per entry, then "Install from a link" with its warning text, unchanged. No "Restore built-in plugins" in the store edition; Install replaces it.

The Library and Search texts depend on "no plugin", not on the edition, so there is one rule. Design W2 of `add-plugin-runtime` stands: the library must work whatever the host does. While the host starts or has failed, both screens show what they show today.

No onboarding screen and no pop-up at first start: a user who only imports files never needs a plugin.

### D5. Updates, reinstalling, backups

- **Update of an existing store installation (A2).** Install records and packages are in the app's own storage and are not touched. `offer` mode only refreshes what is installed. No new consent is asked for a plugin that is already there; a newer version that wants more access is held until the user approves, as today. A bundled plugin that a later app version adds is offered, not installed.
- **Remove and install again.** Removal already wipes settings, keys, cookies, logs and the pinned key. The entry shows Install again; the next install asks for consent and starts empty.
- **Library backup.** It holds no plugins, plugin settings or keys, in either edition. Restoring one into a store edition without plugins brings back the books and installs nothing; the user picks plugins in Settings. The import screen needs no new text.
- **Android and iOS device backups.** These carry the database and the plugin packages but no secrets (`docs/platform-config.md`), so a phone moved this way keeps its plugins and asks for sign-in again. Unchanged.

### D6. Two protections that the first start makes necessary

**Reserved ids.** In the open edition LibriVox is installed from the start, so a stranger's package with the id `org.golpo.librivox` is refused as another publisher. In the store edition the id is free at first. A stranger's package could take it, after the unverified warning, and the list of offered plugins would then show "Installed" next to LibriVox, because it goes by id; the real LibriVox could no longer be installed. The host therefore refuses a package with an id from the bundled index unless the first-party key signed it. The list is the whole index, placeholder entries included, and not the prefix `org.golpo.`, because the development-only `org.golpo.mockstore` is installed by link.

**Leftover secrets.** `docs/platform-config.md` says that iOS keeps keychain items when the app is deleted and that secure storage must therefore be wiped before every fresh install of a plugin id. The code search for this plan found the wipe on removal only. Until now a store user could install only first-party plugins, so a leftover key could reach only its owner. With installs by anyone, a stranger's package could reuse an id and read it. Task 1.5 first writes the failing test and then adds the wipe, or closes with the test alone if the wipe is found elsewhere.

Both apply to both editions, because the host has no edition.

### D7. What the proofs prove afterwards

**Guard** (`tools/release/guard/markers.json`, `guard.mjs`). The open-only list keeps the distribution texts: `about-open-name`, `about-direct-install`, `about-releases-page`, `about-altstore`, `update-*`, `installer-lookup-native`, and both `addresses`. A new list, `inBoth`, takes `link-install-ui`, `link-field-ui`, `link-install-code`, `package-download-code`, `repository-install-*`, `manifest-link-*`, `file-install-*`, `manifest-file-*`, `unverified-warning`, `unverified-risk-tick`, `about-open-line` (the About line of both editions, task 5.6) and `link-update-checks`. A build of either edition without one of them fails. So the guard stops proving "the store edition cannot install" and starts proving "no edition can install without the warning". `inNoBuild` (`qr-install-ui`) is empty for the store edition as well: the entry stays as "in no build", and its text changes from "open-only" to "not built".

**Parity** (`tools/flavour-parity/safety-set.mjs`, `make flavour-parity`). The tests that were left out because "the file route is absent in store" join the compared set. `store-routes-absent` is replaced by two jobs that each run in one edition: the first start of the store edition installs nothing, and the first start of the open edition installs the bundled ones (in these tests a development bundle, with Project Gutenberg; D14 has its own tests). What stays excluded needs a reason that is not the edition.

**Store-only tests** (`tools/test.sh`). `safe_mode_test.dart` goes. `update_checker_store_build_test.dart` and `no_releases_requests_test.dart` stay and matter more, since the store edition now talks to GitHub for plugins. The second one forbids whole hosts for release files (`release-assets.githubusercontent.com`); that stays right only while no recorded journey installs a plugin from a repository, so no such journey is added to it.

**No protection gets weaker.** These tests must pass in both editions, with their assertions untouched:

| Protection | Tests |
|---|---|
| Sandbox and limits | `golpo_plugin_host/test/security/sandbox_escape_test.dart`, `resource_abuse_test.dart`, `test/native/*`, `test/runtime/watchdog_test.dart` |
| Permissions, network, storage | `test/security/network_policy_test.dart`, `storage_isolation_test.dart`, `contract_abuse_test.dart`, `test/services/*` |
| Consent and the unverified warning | `app/test/features/plugins/consent_sheet_test.dart`, `consent_secret_settings_test.dart`, `permission_diff_test.dart`, `account_warning_test.dart`, `features/plugin-management/consent.feature` |
| Signature, trust, revocation, updates | `test/security/trust_pipeline_test.dart`, `same_id_install_test.dart`, `link_update_security_test.dart`, `unpacked_form_test.dart`, `bundled_route_trust_test.dart`, `test/install/signature_test.dart`, `installer_test.dart`, `update_test.dart` |
| Spending | `test/gateway/acquire_test.dart`, `acquire_call_sites_test.dart`, `credit_ledger_test.dart`, `app/test/features/plugins/confirm/` |

### D8. The open edition

It keeps its built-in plugins, "Restore built-in plugins", its About line and its updater. The decision does not ask for a change and none of its texts change. It gets the report button (D15). Three more things reach it because the code is shared: the refusal of a stranger's package with a Golpo plugin id, the wipe before a fresh install, and the hint in Library and Search when the user has removed every plugin. A removed built-in plugin is shown by its name and no longer by its id.

### D9. The store review position

Read on 2026-12-26 as plain page reads, and again on 2026-12-27: every quotation and page date below is unchanged. The owner has decided and was told of the risk; this section is for preparing the submission, not for reopening the decision.

**Apple, App Review Guidelines** (https://developer.apple.com/app-store/review/guidelines/, "Last Updated: October 16, 2026"):

- 2.5.2: "Apps should be self-contained in their bundles, and may not read or write data outside the designated container area, nor may they download, install, or execute code which introduces or changes features or functionality of the app, including other apps."
- 2.5.19: "Don't include any hidden, dormant, or undocumented features in your app; your app's functionality should be clear to end users and App Review."
- 4.7: "Apps may offer certain software that is not embedded in the binary, specifically HTML5 and JavaScript mini apps and mini games, streaming games, chatbots, and plug-ins." and "You are responsible for all such software offered in your app, including ensuring that such software complies with these Guidelines and all applicable laws. Software that does not comply with one or more guidelines will lead to the rejection of your app."
- 4.7.1: the software must "include a method for filtering objectionable material, a mechanism to report content and timely responses to concerns, and the ability to block abusive users" and "follow Guideline 3.1 in order to offer digital goods or services to end users."
- 4.7.2: "Your app may not extend or expose native platform APIs or technologies to the software without prior permission from Apple."
- 4.7.3: "Your app may not share data or privacy permissions to any individual software offered in your app without explicit user consent in each instance."
- 4.7.4: "You must provide an index of software and metadata available in your app. It must include universal links that lead to all of the software offered in your app."
- 4.7.5: "Your app must provide a way for users to identify software that exceeds the app's age rating, and use an age restriction mechanism based on verified or declared age to limit access by underage users."
- 3.1.1: "If you want to unlock features or functionality within your app, (by way of example: subscriptions, in-game currencies, game levels, access to premium content, or unlocking a full version), you must use in-app purchase. Apps may not use their own mechanisms to unlock content or functionality, such as license keys, augmented reality markers, QR codes, cryptocurrencies and cryptocurrency wallets, etc."
- 5.2.3: "Apps should not facilitate illegal file sharing or include the ability to save, convert, or download media from third-party sources (such as Apple Music, YouTube, SoundCloud, Vimeo, etc.) without explicit authorization from those sources."
- 2.3.1(a): "All new features, functionality, and product changes must be described with specificity in the Notes for Review section of App Store Connect (generic descriptions will be rejected) and accessible for review."

**Apple Developer Program License Agreement**, section 3.3.1(B) "Executable Code" (https://developer.apple.com/support/terms/apple-developer-program-license-agreement/; the page says "including its Schedule 1 last updated October 29, 2026" and that the version accepted in the developer account is the binding one): "Except as set forth in the next paragraph, an Application may not download or install executable code. Interpreted code may be downloaded to an Application but only so long as such code: (a) does not change the primary purpose of the Application by providing features or functionality that are inconsistent with the intended and advertised purpose of the Application (b) does not bypass signing, sandbox, or other security features of the OS; and (c) for Applications distributed on the App Store, does not create a store or storefront for other Applications."

**Google Play, Device and Network Abuse** (https://support.google.com/googleplay/android-developer/answer/16559646?hl=en; the page shows no revision date):

- "An app distributed via Google Play may not modify, replace, or update itself using any method other than Google Play's update mechanism. Likewise, an app may not download executable code (such as dex, JAR, .so files) from a source other than Google Play. This restriction does not apply to code that runs in a virtual machine or an interpreter where either provides indirect access to Android APIs (such as JavaScript in a webview or browser)."
- "Apps or third-party code, like SDKs, with interpreted languages (JavaScript, Python, Lua, etc.) loaded at run time (for example, not packaged with the app) must not allow potential violations of Google Play policies."

**Likely a problem (Apple).**

1. 2.5.2. A plugin from a link is downloaded code that adds a catalogue. This is the most likely reason for a refusal. The answer is 4.7, which names plug-ins, and 3.3.1(B), which allows interpreted code.
2. The conditions of 4.7. Golpo cannot vouch for, filter, list or age-rate software that a user brings by link. 4.7.4 asks for an index of all software offered. Golpo can say that it offers two plugins and that a link is the user's own choice; whether Apple accepts that is unknown.
3. 5.2.3. A plugin by someone else could download audio without permission, and Apple holds the app responsible.
4. 3.1.1. Keys typed for TorBox or Premiumize, and credits of a store plugin, may be read as unlocking content outside in-app purchase. That exposure exists today; plugins by others widen it.

**Likely not a problem.** Google Play: the plugins are JavaScript in an interpreter with no direct Android access, which the policy exempts by name. The second quote still makes Golpo answerable for what a plugin does.

**What may reduce the risk.** The offered plugins are in the binary and reviewed with it. Consent names every permission, and every web site unless the plugin asks for `"*"`; then it says "Can contact any website" and there is no list. The offered LibriVox plugin is such a plugin (since API 1.3), so this argument is weaker than it was. Nothing in the app lists, advertises or links to plugins by others. The review notes say plainly that plugins can be added and how, with a test plugin for the reviewer (draft: `trust-and-policy.md`, section 12). The About line "Plugins can be installed from links." is still built by the open edition only. Golpo can disable a harmful plugin with its signed revocation list, in an app update. The report button (D15) answers part of 4.7.1. The store edition keeps no update check and names no other channel.

**Unknown.** How a reviewer weighs 2.5.2 against 4.7 for an app like this; whether the host API counts as "native platform APIs" (4.7.2); whether pasted links count as "offered"; which age rating Apple's questions lead to. No precedent was looked for, and none is claimed. Both texts change, so task 8.2 reads them again just before a submission.

If Apple refuses, the open edition through AltStore is not affected, and nothing is changed without the owner (D12, question 1).

### D10. Specs that are not archived yet

`openspec/specs/` is empty: the specs changed here are still deltas inside `add-plugin-runtime`, `add-open-distribution`, `add-reference-plugins` and `add-companion-texts`. The trace check reads all of them together and does not let one change remove a scenario of another. So the commit that deletes or renames a feature scenario edits the same scenario in the older spec, in the same commit, to the text of this change. Task 5.5 then compares every requirement of this change with its older copy. This change must be archived after those four.

The new board prefix is `OSP` (`tools/board/prefixes.json`).

### D11. Open tasks of `add-open-distribution`

| Task | What happens |
|---|---|
| 1.14 (turn the build-flavours scenarios green) | **waits** for tasks 3.4, 3.5 and 4.3 here: the guard, parity and define scenarios change |
| 2.12 and 3.11 (install guide, Android and iOS) | **change**: "the open edition is the one that installs plugins" is no longer a reason to choose it. The reasons are direct download, built-in plugins and in-app update notices. Write them after 5.3 here |
| 3.6 (AltStore texts) | **changes**: the description may not say that only this edition installs plugins |
| 1.12 (build check for both editions) | **goes on**: it calls `make guard-flavours` and `make flavour-parity`, whose contents change under it |
| 1.17 (isolation check) | **goes on**, unaffected |
| 4.5 to 4.9 and the rest of groups 4 and 5 | **go on**; they take their defines from `tools/lib/flavour.sh`. No store edition may be submitted before task 8.2 here is done; the first open release (5.2) does not wait |
| dropped | none |

Outside that change: `add-reference-plugins` 2.11 (signing with the owner's key) is needed before any release build of either edition can run plugins at all. The mock store journeys (6.4, 6.5, 6.7 there) use the open edition and are unaffected.

### D12. Open questions for the owner

Two questions of the first draft are answered (owner decisions of 2026-12-27, `openspec/config.yaml`) and built by this change: Project Gutenberg, which finished versions leave out (D14), and the report button (D15).

Two are left for the time of the store submission. No task waits for them.

1. **If Apple refuses the iPhone app because people can add plugins from anywhere, what then?** Recommended: submit it the way you decided. If Apple refuses, we stop and show you their words, and you choose. The likely fallback is an iPhone store version that offers only the two Golpo plugins, while Android and Golpo Open stay as they are.
2. **Which age rating will you choose in the stores?** You fill in that questionnaire. Recommended: answer it as an app that can show content by others that you have not checked, even if the rating comes out higher; a rating that looks too low is one more reason to refuse the app.

### D13. Inventory: every place that states or enforces the old rule

Found with a search for the constant, its define, "safe mode", "bundled", "built-in" and "store edition", on `main` at the start of this change. A task that finds another place adds it to its own commit and reports it.

| Place | Task |
|---|---|
| `packages/golpo_plugin_host/lib/src/install/`: `bundled_plugins.dart` | 1.3 |
| same folder: `store_policy.dart`, `installer.dart`, `update.dart`, `unpacked_validation.dart`, `unpacked_source.dart`, `manifest_link.dart`, `manifest_file.dart`, `repo_resolver.dart`, `link_updates.dart`, `install_outcome.dart`, `install_source.dart`, `archive_reader.dart`, `package_verifier.dart`; `trust/first_party_keys.dart`; `golpo_core/lib/src/plugins/package_error.dart` | 3.2 |
| `plugin_host.dart`, `lib/src/testing/host_world.dart`, `lib/src/testing/open_library_world.dart` | 1.3, 3.2 |
| `services/sign_in_callback.dart`, `services/sign_in_service.dart`, `runtime/plugin_runtime.dart`, `app/android/app/build.gradle.kts`, `app/android/app/src/main/AndroidManifest.xml` (comment) | 4.2 |
| `policy.dart` | 4.3 |
| Host tests: `test/install/` (`safe_mode_test.dart`, `bundled_test.dart`, `installer_test.dart`, `manifest_file_source_test.dart`, `manifest_link_fetch_test.dart`, `package_fetch_test.dart`, `remove_test.dart`, `sdk_interop_unpacked_test.dart`, `secret_settings_wipe_test.dart`, `unpacked_validation_test.dart`, `update_source_test.dart`, `update_test.dart`, `bundled_seeding_test.dart`), `test/security/` (`trust_pipeline_test.dart`, `unpacked_form_test.dart`), `test/trust/trust_store_test.dart`, `test/dev/dev_package_fetch_test.dart`, `test/steps/` (`store_safe_steps.dart`, `management_update_steps.dart`, `manifest_link_steps.dart`, `plugin_package_steps.dart`, `release_server_steps.dart`, `revocation_steps.dart`, `trust_steps.dart`, `unpacked_steps.dart`, `update_source_steps.dart`), `test/support/` (`link_update_rig.dart`, `management_rig.dart`) | 3.2 |
| `golpo_core/test/plugins/manifest_model_test.dart`; `packages/plugin_sdk/src/manifest/errors.ts`, `error-help.json`, `test/docs-gen-errors.test.ts`; `tools/plugin-fixtures/lib/vectors_package.dart`, `vectors/package.json`, `vectors/README.md` | 3.2 |
| `app/lib/features/plugins/add/add_plugin_screen.dart`, `list/plugin_list_screen.dart`, `list/plugin_list_text.dart`, `providers/plugin_models.dart` | 2.2, 2.3 |
| `app/lib/features/search/search_recents.dart`, `search_text.dart`; `app/lib/features/library/library_screen.dart` | 2.4 |
| `app/lib/features/plugins/host/plugin_host_providers.dart`, `host/host_plugin_port.dart`, `providers/plugin_host_port.dart`, `providers/plugin_providers.dart` | 2.5, 3.3 |
| `app/lib/features/plugins/add/install_source_controls.dart`, `install_sources.dart` | 3.3 |
| `app/lib/flavour/flavour.dart`, `features/settings/backup/backup_text.dart`, `features/settings/about/install_source_text.dart`, `features/updates/update_check_policy.dart` | 4.2 |
| App tests with the constant or a `storeSafe` fake: `app/test/features/plugins/` (`a11y_test.dart`, `add_plugin_test.dart`, `credit_alert_test.dart`, `host/host_plugin_port_test.dart`, `install_sources_test.dart`, `link_update_ui_test.dart`, `manifest_file_install_test.dart`, `manifest_link_install_test.dart`, `plugin_detail_test.dart`, `plugin_list_test.dart`, `providers_test.dart`, `repo_install_test.dart`, `settings_rows_test.dart`), `app/test/steps/app_storesafe_mode_is_on.dart`, `app/test/support/` (`manifest_install_harness.dart`, `plugin_ui_harness.dart`, `secret_settings_harness.dart`), `app/integration_test/plugin_journey_test.dart` | 3.3 |
| `app/test/flavour/` (`flavour_test.dart`, `backup_copy_test.dart`, `backup_migration_test.dart`, `no_releases_requests_test.dart`), `app/test/features/updates/update_checker_store_build_test.dart`, `app/test/features/plugins/sign_in/sign_in_source_test.dart` | 4.2 |
| Features of `plugin-management`: `safe-mode`, `add-plugin`, `manifest_link`, `plugin-list`, `bundled-plugins`, `plugin-host-start`; of `plugin-package`: `unpacked`, `signature` | 1.1, 2.1, 3.1 to 3.3 |
| Features of `plugin-librivox`, `plugin-open-library`, `plugin-gutenberg`: `bundled` | 2.1, 2.5 |
| Features of `build-flavours`: `safety-parity`, `guard-test`, `flavour-and-flag-agree`, `building-with-a-flavour`, `nothing-remote-can-flip-the-flavour`; `tools/test/steps/build-flavours.steps.js`, `flavour-parity.steps.js` | 3.1, 3.4, 3.5, 4.1, 4.3 |
| `tools/release/guard/markers.json`, `guard.mjs` and tests | 3.4 |
| `tools/flavour-parity/safety-set.mjs`, `parity.mjs` and tests | 3.5 |
| `tools/lib/flavour.sh`, `tools/test.sh`, `tools/e2e-android/build.sh`, `tools/e2e-ios/build.sh`, and the tests `tools/android/test/build_android_test.sh`, `tools/ios/test/build_ios_test.sh`, `tools/e2e-android/test/run.test.mjs`, `tools/e2e-ios/test/run.test.mjs`, `tools/release/test/make-ipa-command.test.mjs`, `tools/release/test/release-android-open.test.mjs` | 4.3 |
| `tools/check-docs/check-docs.mjs` and its test, `docs/store-safe-mode.md` | 4.3 |
| `docs/plugins/guides/` (`publishing.md`, `getting-started.md`, `troubleshooting.md`, `glossary.md`, `account.md`), `docs/plugins/reference/` (`errors.md`, `limits.md`, generated), `packages/plugin_sdk/README.md`, `src/docs/limit-descriptions.ts`, `src/docs/fragments/trust-levels.md`, `skills/golpo-plugin/SKILL.md` with its copies in `.claude/skills/` and `.agents/skills/`, `tools/test/steps/plugin-author-docs.steps.js`, `features/plugin-author-docs/authoring-guidance.feature` | 5.1, 5.2 |
| `plugins/org.golpo.gutenberg/` (`src/contact.ts`, `POLICY.md`, `README.md`, `FILE-HOSTS.md`, `manifest.json`, `package.json`, `test/generator.test.ts`), `tools/guardrails/gutenberg-contact.sh` and its test, `tools/test/steps/plugin-gutenberg.steps.js`, `add-companion-texts` design D13: the rule of D14, not the old edition rule | 6.1 to 6.4 |
| `README.md`, `docs/flavours.md`, `docs/device-tests.md`, `docs/dev-container.md`, `docs/platform-config.md`, `docs/downloads-device-checklist.md`, `docs/librivox-debrid-device-checklist.md` | 5.3 |
| `packages/golpo_plugin_host/doc/trust-and-policy.md`, `doc/host-api-v1.md`, `tool/check_trust_doc.dart`, `test/trust/trust_doc_test.dart`; `add-plugin-runtime` `design.md` D10, D11, W8 and the risk list | 5.4 |
| `openspec/config.yaml` (context lines on the two flavours, manifest links, distribution, "Store builds install bundled plugins only", the parity decision of 2026-12-25), the specs, designs and proposals of `add-plugin-runtime`, `add-open-distribution`, `add-reference-plugins`, `add-companion-texts` | 5.5 |

Read and right as they are: `docs/plugins/guides/security.md`, `docs/plugins/reference/host-api.md` and `packages/plugin_sdk/types/host.d.ts` (they describe the two callback addresses), `docs/first-party-key.md`, `docs/releasing.md`, `tools/build-check/verify.mjs` (the packages stay in both builds), `app/android/app/src/open/README.md`. Ticked tasks in `tasks.md` files are history and stay.

### D14. No finished version has Project Gutenberg

Owner decision of 2026-12-27: Project Gutenberg is left out of finished versions for good. They offer only LibriVox and Open Library, the owner signs no policy, and nobody writes to Project Gutenberg. The plugin stays in the repository and in development builds as an example. This replaces the plan of the same day (Golpo's GitHub page as contact, the owner's `Contact:` line in `POLICY.md`, version 0.2.0), of which only the ban on an email address as contact is left.

**The rule** is one list, `neverReleasedPluginIds` in `packages/golpo_plugin_host/lib/src/install/never_released.dart`. It depends on no contact, policy file or key. The app is built from that file and the tools read the same file (`neverReleased` in `tools/release/first-party-packages.mjs`), so there is no second list to forget; a tool that cannot read it stops. It holds in four places:

1. `tools/bundle-plugins.sh --release` leaves the plugin out, refuses it when asked for by name, and removes the package that an earlier development bundle left in the folder.
2. `make sign-first-party` builds a release bundle, and refuses to use the owner's key if the plugin is in it all the same.
3. Once the app holds a real key, the committed bundle is a release bundle: its check refuses the plugin as a file and as an index entry.
4. At run time a product build lists `BundledPluginIndex.offeredEntries`, which leaves the plugin out even when its package is in the app, signed and not marked as a placeholder. Its id stays reserved for Golpo's key (D6), also when the index no longer names it.

**What went.** The sign-off gate (`gutenberg-policy-signoff.sh`) made sure that the owner had reviewed the access policy in the last 180 days before the plugin could be packed, and the contact rule kept a plugin with a made-up address out of finished versions. Both protected a release that now cannot happen. A development bundle marks the plugin's entry as a placeholder in any case.

**Until the owner's key is in the app** the committed `app/assets/plugins` is a development bundle, and Flutter puts the whole folder into every build. A release build of that tree therefore holds the package as a file, without listing it. It is no finished version: it refuses the TEST ONLY key, and `make release-prepare` refuses the tree. **Afterwards** development builds hold the same two plugins as finished ones; the example is then built from `plugins/org.golpo.gutenberg` only.

**Companion texts in a finished version** have no source of their own. A listener adds an EPUB, MOBI or TXT file; a plugin that they add can offer texts. The card and the Link a text screen say so.

### D15. "Report a problem with this plugin"

Owner decision of 2026-12-27. The button is on the plugin detail screen (`app/lib/features/plugins/detail/`), for every installed plugin, Golpo's own included.

**Both editions.** A stranger's plugin can misbehave in either, the owner's words name no edition, and one screen is simpler to test. It is the only new button in the open edition.

**The way out.** It uses the existing `ExternalLinkLauncher` (`externalLinkLauncherProvider`) and the existing sheet that shows the full address with Open and Cancel. Under the button: "Opens GitHub in your browser. You need a GitHub account, and reports are public."

**The address** is the constant `https://github.com/gamesbrainiac/golpo/issues/new` with `title` and `body`:

- title: "Problem with plugin: `<name>` `<version>`"
- body: "Plugin: `<name>`", "Version: `<version>`", then "What went wrong?" and "Please leave out passwords, keys and other private details."

Nothing else goes in: no id of an installation, no settings, keys, account, library, device, app version or edition. The function that builds the address takes two strings, name and version, so it has no access to anything more.

**What GitHub learns, and when.** The app sends nothing. But the name and version are part of the address, so GitHub receives them when the browser opens the page, before anything is posted. "Nothing is sent until the person posts it" is true of the report, not of these two values. That is why the sheet shows the whole address first.

**The name is untrusted.** It comes from the plugin's manifest (at most 40 characters). For the address, control characters, line breaks, direction marks and backticks are removed, name and version are cut to limits kept in the policy file, and both stand inside backticks, so GitHub shows them as plain text and an `@name` notifies nobody. The query is percent-encoded by `Uri`, so a name cannot add a parameter. Spaces must become `%20` or whatever form `UrlLauncherExternalLinkLauncher.isLaunchable` accepts, because it launches only an address equal to its own resolved form.

**The page and the store edition.** Checked on 2026-12-27: the repository is public, issues are on, and there is no issue template, so the page is GitHub's plain form with our text. Without a GitHub login the browser shows GitHub's sign-in page first and then returns. The text names no edition, download or other store. The repository's front page, one tap further, does describe the open edition; the button therefore opens the new-issue form and never the front page. If an issue template or contact links are added later, they must not send people to the open edition; task 7.2 adds a test for `.github/ISSUE_TEMPLATE`. The guard's address check looks for the releases repository `gamesbrainiac/golpo-releases`, which this address does not contain.

This answers a part of Apple's 4.7.1 ("a mechanism to report content and timely responses to concerns"). The timely responses are up to whoever reads the issues.

## Risks / Trade-offs

- [Apple refuses the app] → D9; the owner chooses the next step; two commits bring the gates back; the open edition is not affected.
- [A sign-in hangs because Dart and Gradle disagree on the callback scheme] → one commit, one test comparing both, a required argument instead of a default.
- [A new user finds no way to books] → hints in Library and Search, the offered list one tap away; task 8.4 tries it on a device.
- [A finished version has no online source of texts] → decided (D14); the screens name the file from the device first.
- [A release build of a tree with the TEST ONLY key still holds the Project Gutenberg package as a file] → it is never listed, and no release is made from such a tree (D14).
- [Reports are public and need a GitHub account] → said under the button; a person without an account cannot report from the app.
- [The parity run gets longer] → it is outside `make check`; the task reports the time.
- [Old spec text and new spec text side by side] → D10 and task 5.5.

## Migration Plan

Order: host support, screens, switch the store edition to `offer`, open the routes with guard and parity, one constant, documents, Project Gutenberg and report button (independent of the rest), closing. `main` works after every task. Rollback of the plugin decision: revert tasks 3.3 and 3.2, in that order (and first 4.3 and 4.2 if they are in). No data migration in either direction.

## Open Questions

The two questions of D12, both for the time of the store submission, and assumptions A1 and A2, which the owner has not answered. No task waits for them.
