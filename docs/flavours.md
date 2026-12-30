<!-- docs-check -->
# Build flavours

Golpo builds two flavours from one codebase and one set of sources: `store` and `open`. This page says what is true on
`main` today. Where the plan (`openspec/changes/add-open-distribution/`) goes further, the text says **Planned, not
built** so you can tell the two apart.

## The two flavours

| | `store` | `open` |
|---|---|---|
| Meant for | the App Store and the Play Store; starts without plugins and offers LibriVox and Open Library | installing outside a store, with its plugins ready at the first start, Audnexus on offer, and its own update check |
| Android application id | `me.nafiulis.golpo` | `me.nafiulis.golpo.open` |
| Android launcher label | `Golpo` | `Golpo Open` |
| About says | `Store edition` | `Open edition` |
| iOS bundle id | `me.nafiulis.golpo` | `me.nafiulis.golpo.open` |
| iOS Live Activity extension id | `me.nafiulis.golpo.LiveActivity` | `me.nafiulis.golpo.open.LiveActivity` |
| iOS home screen name | `Golpo` | `Golpo Open` |

The ids and the label come from `tools/versions.env` (`APP_ID`, `APP_ID_OPEN`) and `app/android/app/build.gradle.kts`
(`productFlavors`). The flavour is fixed when the app is compiled: no setting, plugin or server answer can change it.

The iOS ids and names are set by Xcode configurations (see [iOS](#ios) below), not by `tools/versions.env`;
`tools/release/print-bundle-ids.sh` prints what Xcode resolves for each edition and a test checks it against
`tools/versions.env`.

## Plugins at the first start

The plugins that a finished version of both editions has are LibriVox and Open Library. A development build also has Project Gutenberg, as an
example; no finished version ever has it (`neverReleasedPluginIds` in
`packages/golpo_plugin_host/lib/src/install/never_released.dart`; a release build has
[another folder of plugins](first-party-key.md#two-folders-one-for-releases-one-for-development)), so a listener links a text from a file there.
The `open` edition installs its plugins at its first start. The `store` edition starts without plugins and
offers them under Settings, Plugins and Settings, Plugins, Add plugin; each is installed only after the listener accepts
its consent screen. An update of either edition keeps the installed plugins, their settings and their keys.

**Audnexus** is in the `open` edition only, on Android and iPhone (owner's decision of 2026-12-30). `open` offers it under Settings, Plugins,
Add plugin, "More plugins from Golpo", and never installs it by itself: not at the first start, not after an update and not with "Restore
built-in plugins". Its data comes from the public Audnexus service, which takes it from Audible's catalogue, and covers load from an Amazon server
(`m.media-amazon.com`). A copy that was installed from a file before stays the only one, with its settings. The list is
`openEditionOnlyPluginIds` in `packages/golpo_plugin_host/lib/src/install/open_edition_only.dart`. A `store` build does not contain the package:
the build takes the list in `app/store_plugins` and only the packages that it names. `make build-check` and `make guard-flavours` look at
the finished files and fail when the package is in a store build. In the `store` edition a package that Golpo signed still installs from a file or a link.

`editionBundledPlugins` in `app/lib/features/plugins/host/plugin_host_providers.dart` is the one place that decides whether an edition
installs its plugins or offers them.
Device checks on a store build therefore start with installing the plugin they need. The steps for an Android tablet and an iPhone are in
[store-edition-device-checklist.md](store-edition-device-checklist.md).

## Build defines

`tools/lib/flavour.sh` is the one place that knows the flavours and the defines each passes. Every build script sources
it, so a build cannot name a flavour without the agreeing defines.

| Flavour | Defines passed |
|---|---|
| `store` | `--dart-define=GOLPO_FLAVOUR=store` |
| `open` | `--dart-define=GOLPO_FLAVOUR=open` `--dart-define=GOLPO_RELEASES_REPO=<RELEASES_REPO from tools/versions.env>` |

`app/lib/flavour/flavour.dart` reads them into compile-time constants and checks that they agree: `store` takes no
`GOLPO_RELEASES_REPO`, and any other flavour name is refused. A build whose defines disagree **does not
compile** (constant evaluation divides by zero in every build mode), and `main` repeats the check at run time with a
readable message.

One legacy case remains in the Dart code: an absent `GOLPO_FLAVOUR` is treated as `open`. No make target produces it;
only a hand-typed `flutter build` without defines does, and on Android that also fails because `--flavor` is required.

## Build commands

Every build names its flavour. Android builds need the Android SDK; nothing here installs onto a device except the
`install-android-*` targets.

```sh no-check
make build-android-store
make build-android-open
```

Each builds the debug APK of that flavour with `--flavor` and the defines above, checks the APK and prints its path:
`app/build/app/outputs/flutter-apk/app-store-debug.apk` and `app/build/app/outputs/flutter-apk/app-open-debug.apk`.

```sh no-check
make build-android-host
```

`build-android-host` is the host build check the task briefs use. It is the `store` flavour, not a third flavour.

```sh no-check
make build-android-dev
```

`build-android-dev` is a development-only debug APK of the **open** flavour for the local mock store (see
`make help` for its `DEV_*` settings). It needs the development CA from `tools/mock-store/pki/gen.sh`.

```sh no-check
make release-android-open TAG=v0.0.1-rc.1
```

`release-android-open` builds the open edition's four **release** APKs (universal and one per ABI, same application id
and version code) signed with the debug key, as placeholders that cannot be published, in
`build/release/android-open/`. [releasing.md](releasing.md) says what it checks.

```sh no-check
make release-ios-open TAG=v0.0.1-rc.1
```

`release-ios-open` (macOS with Xcode only) builds the open edition for iPhone and packs an **unsigned** IPA for AltStore
or SideStore in `build/release/ios-open/`; it needs no Apple account. [releasing.md](releasing.md#the-unsigned-ipa-for-iphone-task-32) says what it checks.

Install and run need a device and are not part of any check:

```text
make install-android-store     # build, install and launch the store flavour on the one attached device
make install-android-open      # the same for the open flavour; it installs beside the store one
make run-android-store         # flutter run (hot reload)
make run-android-open
```

The targets without a flavour (`build-android`, `build-ios`, `install-android`, `run-android`,
`container-build-android`) and any unknown flavour (`build-android-beta`) fail at once with exit status 2 and the list
of valid flavours (`store, open`), and build nothing:

```sh expect-exit=2
make build-android
```

The container builds (podman) follow the same pattern: `make container-build-android-store` and
`make container-build-android-open`.

### The device-test copy is not an edition

Gradle has a third product flavour, `e2e`: the separate copy of the app that `make e2e-android` installs for the
device journeys and removes afterwards ([device-tests.md](device-tests.md)). Its id is `me.nafiulis.golpo.e2e` and its
label "Golpo test". It exists only in a debug or profile build that passes `GOLPO_E2E=true`, which only
`tools/e2e-android/build.sh` does: every other build has no `e2e` variant at all, and a build with the define has no
`store` or `open` one. It is compiled as the open edition, because the device journeys expect its plugins at the first start, but without a releases repository, so it makes no update check.
`tools/lib/flavour.sh` does not know it, so no
`build-*`, `install-*` or `run-*` target accepts the name, and the edition checks and the parity run cover `store` and
`open` as before.

On iOS the Xcode project knows nothing of the test copy. `tools/e2e-ios/build.sh`, for `make e2e-ios`, builds the `open`
scheme with `GOLPO_BUNDLE_ID_SUFFIX` and `GOLPO_DISPLAY_NAME` set from outside, which gives the same id and label, and
moves the result to `build/e2e-ios/`, so no `build-ios-*` target finds it in the shared output folder.

### iOS

macOS with Xcode only. The builds are unsigned simulator debug builds.

```sh no-check
make build-ios-store
make build-ios-open
```

Each runs `flutter build ios --simulator --debug --no-codesign --flavor <edition>` with the defines above, then
reads the built `Runner.app` and fails (exit 24) unless the app and its Live Activity extension carry the edition's
bundle id and display name, and (exit 22) unless both say minimum iOS 16.1. Both targets write to the same
`app/build/ios/iphonesimulator/Runner.app`, so the second build replaces the first. The targets without an edition
(`make build-ios`) and an unknown one fail at once with exit status 2; an edition whose Xcode scheme is missing fails
with exit status 14 and does not fall back to the base `Runner` scheme.

How the project is set up (`app/ios/Runner.xcodeproj`):

- two shared schemes, `store` and `open`, built with the configurations `Debug-store` and `Release-store`, and
  `Debug-open` and `Release-open`. Flutter's `--flavor` needs exactly these names. There are no `Profile-` ones: a
  profile build of an edition fails for lack of its configuration.
- the edition's identity is in `app/ios/Flutter/Store.xcconfig` and `Open.xcconfig` (`GOLPO_BUNDLE_ID_SUFFIX`,
  empty or `.open`, and `GOLPO_DISPLAY_NAME`). `Debug-store.xcconfig` and the three others include `Debug.xcconfig` or
  `Release.xcconfig` and then the edition's file, and are the base configuration of the Runner and extension targets.
- the app's id is `me.nafiulis.golpo$(GOLPO_BUNDLE_ID_SUFFIX)` and the extension's
  `me.nafiulis.golpo$(GOLPO_BUNDLE_ID_SUFFIX).LiveActivity`; both `Info.plist` files take `CFBundleDisplayName` from
  `$(GOLPO_DISPLAY_NAME)`. The base `Debug`, `Release` and `Profile` configurations (the `Runner` scheme, for Xcode
  only) stay the store edition with the same values set on the targets.
- the minimum is 16.1 in every configuration, and nothing names a team, certificate, profile or entitlement: the
  builds are not signed, and what signing would need is the owner's Apple account.

What a built bundle shows, for the store and the open edition:

| | store | open |
|---|---|---|
| App `CFBundleIdentifier` | `me.nafiulis.golpo` | `me.nafiulis.golpo.open` |
| App `CFBundleDisplayName` | `Golpo` | `Golpo Open` |
| Extension `CFBundleIdentifier` | `me.nafiulis.golpo.LiveActivity` | `me.nafiulis.golpo.open.LiveActivity` |
| Extension `CFBundleDisplayName` | `Golpo` | `Golpo Open` |
| `MinimumOSVersion` (app and extension) | `16.1` | `16.1` |

Neither build has been installed on an iPhone or a simulator, so that the two editions install side by side, that the
Live Activity of each reaches only its own app, and that AltStore accepts the open one are not shown yet.

## What differs between the editions

Built today:

- The sign-in callback address of plugins: `golpo-plugin://callback/<plugin id>` in `store`,
  `golpo-open-plugin://callback/<plugin id>` in `open`. Both editions install any plugin, by the same rules.
- Application id and launcher label on Android, bundle id and home screen name on iOS (table above).
- Settings, About names the edition ("Store edition" or "Open edition"), shows the version and build number, and in
  both editions adds "Plugins can be installed from links."
- Update controls, open edition on Android only (compiled out of the store build, which has no update code path and
  makes no update request): a banner above the mini player when a newer stable version is known ("Version 1.5.0 is
  available", a short notes summary, **Download**, dismissible for that version), and in About the **Check for
  updates** switch (on by default; off means no request at all, also after a restart), the status ("Up to date",
  "Version 1.5.0 available", "Could not check right now"), when the last request was sent, and **Check now**.
  **Download** opens the APK for the device's first supported ABI (`arm64-v8a`, `armeabi-v7a`, `x86_64`, else the
  universal one) at `https://github.com/<releases repository>/releases/download/<tag>/golpo-open-<version>-<abi>.apk`
  in the system browser. The app downloads and installs nothing itself.
- The Backup section of Settings says the two editions keep separate libraries and that a backup is how to move
  between them. The store build's text names no download channel.
- The open edition has its own launcher icon, the Golpo logo with a badge (a disc with a plus) at the lower left, on Android and iOS (`tools/brand/README.md`).

What must never differ, and does not: the plugin sandbox and its limits, the permission and consent model, the
capability-gated host API, the unverified-plugin warning and the confirmation before any credit spend.

**Planned, not built** (tasks of `add-open-distribution`):

- About showing where the open edition was installed from and how it updates;
- the build check that builds both flavours before a push and runs the artefact guard (task 1.12);
- release signing, the public releases repository, the unsigned IPA and the AltStore source. Today the only release
  build is the placeholder one of `make release-android-open` (see [releasing.md](releasing.md)), and the release build
  type is signed with the debug key.

## The artefact guard

`tools/release/guard/guard.mjs` inspects finished **release** files (APK, AAB, IPA or an unpacked `.app`) and proves
two things in them.

- **No edition installs plugins without the warning.** A build of either edition holds, in the Dart snapshot of every
  ABI, the plugin install routes (link, repository, manifest link and file), the warning "Unverified plugin — Golpo
  cannot confirm who made this" and the tick "I understand the risk". A build that lacks one of them fails.
- **The editions are apart in how they are distributed.** A store build holds, in no file of the package, the updater of
  the open edition, a text about installing outside the store, the open edition's name, or the address of the releases
  repository or the AltStore source. An open build holds every one of them.

```sh no-check
make guard-flavours
make guard-flavours STORE=path/to/store.aab OPEN=path/to/open.apk
```

The first form builds both release APKs (minutes, no device) and runs the development-trust guard on them too; the
second runs both guards on files that exist (APK, AAB, IPA or `.app`) and builds nothing. The development-trust guard also fails
when a file holds a plugin that no finished version has (`org.golpo.gutenberg.golpo`, `org.golpo.mockstore.golpo`); the first
form compares the plugins with `app/release_plugins` as well. With `OPEN=<file>` alone nothing notices an open package that lacks
Audnexus: the check of the release files does (`first-party-packages.mjs release-artefact`, part of the first form and of the
release commands), and so does `make build-check` for debug builds. Exit 0: right. Exit 1: a leak, a missing marker or the wrong
edition, each named with its file and ABI. Exit 2: a file could not be checked (damaged, unknown layout, no Dart
snapshot, a debug build), which is never a pass. Behind `make` both show as a failed target; run the script itself for
the exact code. A **debug** build cannot be judged: the compiler drops unused code only in release builds, so the
debug APKs of `make build-android-*` hold open-only code in both editions.

What it looks for is `tools/release/guard/markers.json`, with what each text proves: `inBoth` (both editions),
`markers` and `addresses` (open edition only: how it is distributed and updated, and its name) and `inNoBuild` (the QR code button, which neither edition has because no
camera package is chosen; the guard fails when it turns up, so that the list is brought up to date). The texts were
chosen by comparing a store and an open release build, because a text in the source need not be in any build. When a
text is changed or removed in the code, `make check` fails and names it: choose a new one, and confirm it with
`make guard-flavours`.

The updater of the open edition has five markers. `UpdateBanner` and `golpo-open-` (the Download file name) are in the
Dart snapshot of every open build. `Not owner/name` (an error text of the class `UpdateChecker`, whose own name is part
of `LinkUpdateChecker`, the plugins' update check of both editions), `SecureReleasesTransport` and the About text
beginning "Asks GitHub for the newest version" are in the Android ones only, because the app looks for its own updates
on Android only (the list says `"platforms": ["android"]` for those three). A store build of either platform that holds
any of the five fails the guard. The store edition's own test of the same thing is
`app/test/features/updates/update_checker_store_build_test.dart`, which `tools/test.sh` also runs under the store
defines.

The guard also checks **isolation** (`tools/release/guard/isolation.mjs`), because the two editions are installed side by
side and must not share or look at each other's data. From the compiled manifest of an APK or AAB it refuses a shared
user id, any `<queries>` entry, permission, provider authority, intent filter, task affinity or process name that names
the other edition, an authority or custom permission that does not carry its own edition's id (the other edition could
declare the same name), and an exported provider without a permission. From an IPA or `.app` it reads the `Info.plist` of
the app and its extension (URL schemes, `LSApplicationQueriesSchemes`) and the entitlements in their signatures (app
groups, keychain groups, associated domains); an unsigned package, which is what the open release is, embeds none, so the
`*.entitlements` files under `app/ios` are read too. Ids are compared whole (`me.nafiulis.golpo` is a prefix of
`me.nafiulis.golpo.open`), a package whose manifest cannot be read is exit 2, and `cd tools/release && npm test --
isolation` runs the tests.

## Separate data

The two flavours have different application ids, so each has its own sandbox: its own library, settings, plugins,
plugin secrets and downloads. Installing the open edition on a device that has the store edition starts with an empty
library and empty settings, and neither edition reads the other's storage. Both can be installed at once.

## Moving a library between editions: backup

A library backup is the migration path. In the edition you leave: Settings, Backup, **Export library data**, and share
or save the file. In the edition you go to: Settings, Backup, **Import library data**, and pick the file. Merge keeps
what the second library already has; Replace removes it first and asks twice. Importing works across editions because
the backup file does not depend on the flavour.

A backup carries:

- the library: books, files, chapters, folders, covers that exist on disk;
- playback progress for each book;
- bookmarks;
- library and playback settings, and the companion-text links and manual chapter matches.

A backup never carries:

- audio files;
- plugin API keys, sign-in tokens, content keys or any other plugin secret (they live in secure storage, outside the
  library database, and settings whose key names a secret are dropped as a safety net). Plugins that need sign-in ask
  you to sign in again after a restore;
- download network settings (Wi-Fi only, and the per-plugin network choices);
- acquisition history (the record of what the search and download feature fetched);
- search settings and search history choices, which describe the device;
- the choice "Allow any website" of a plugin: it is made on each device, after its warning. This is about Golpo's own backups: the operating system's backup of the whole device may carry the choice;
- device-specific absolute paths.

A backup made by a newer version of the app is refused with a message to update the app first.
