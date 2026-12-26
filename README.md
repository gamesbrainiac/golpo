# Golpo

Golpo is an audiobook player for Android 8+ and iOS 16.1+, built with Flutter. It plays the audiobooks you already have, and a plugin system lets it search catalogues and download books for offline listening.

**Status: in active development. There is no release yet.** The Android app is built and tested on an emulator and one tablet. The iOS app builds for the simulator, and has not been run on a device.

## What it does

- **Library.** Import audiobooks from folders or files, organise them in folders, pick up where you left off, and back up or restore the library.
- **Player.** Chapters, speed, sleep timer, bookmarks, a play queue, lock-screen and notification controls.
- **Search and downloads.** Search every installed plugin at once and download in the background, with pause, resume, and Wi-Fi-only rules.
- **Companion texts.** Link an EPUB, MOBI or plain-text copy of a book and read along; the reader estimates where the audio is in the text.
- **Plugins.** Catalogues and stores are plugins: JavaScript bundles that run in a sandbox with declared permissions, an allowlist of hosts, and signed packages.

### Plugins in this repository

| Plugin | What it provides |
|---|---|
| `org.golpo.librivox` | Public-domain audiobooks from LibriVox. Optionally downloads through TorBox or Premiumize with your own account key. |
| `org.golpo.gutenberg` | Texts from Project Gutenberg, used as companion texts. |
| `org.golpo.openlibrary` | Book details and covers from Open Library. |
| `org.golpo.mockstore` | A reference plugin for a paid store (sign-in, credits, protected downloads). It talks only to the mock store in `tools/mock-store` and exists to prove the plugin API. |

Golpo has no integration with any commercial audiobook store and does not remove DRM.

## Writing a plugin

The plugin author documentation is at **<https://nafiulis.me/golpo/>**. Its source is in [`docs/plugins/`](docs/plugins/README.md), and the SDK (project template, test harness, conformance checks, signing) is in [`packages/plugin_sdk/`](packages/plugin_sdk).

The SDK is not on a package registry yet. Until it is, the getting-started guide shows how to build and install it from this repository.

## Two editions

The app builds in two editions from the same code. They install side by side and keep separate data; a backup moves a library from one to the other. See [`docs/flavours.md`](docs/flavours.md).

| Edition | Application id | Plugins |
|---|---|---|
| Store | `me.nafiulis.golpo` | The built-in plugins only |
| Open | `me.nafiulis.golpo.open` | Built-in plugins, plus plugins installed from a file, link or QR code |

## Building

You need macOS or Linux with:

- [FVM](https://fvm.app), which installs the pinned Flutter (3.50.2, Dart 3.14.2)
- Node.js 24
- JDK 17 and the Android SDK (compile SDK 36) for Android builds
- Xcode for iOS builds (macOS only)

Every pinned version is in [`tools/versions.env`](tools/versions.env).

```sh
make setup                  # resolve dependencies with the pinned toolchain
make check                  # format, analyze, test, BDD scenarios, spec traceability
make build-android-open     # debug APK of the open edition; prints its path
make build-android-store    # debug APK of the store edition
make install-android-open   # build, install and launch on the one attached Android device
make build-ios-store        # unsigned iOS simulator build (macOS with Xcode)
make help                   # every target
```

`make check` is the gate every change passes. It takes about 17 minutes on a recent Apple-silicon Mac.

The same check runs in a container with `make container-check` (podman; see [`docs/dev-container.md`](docs/dev-container.md)), and a small set of checks runs on GitHub Actions for every push to `main` (see [`docs/ci.md`](docs/ci.md)).

Release builds refuse the built-in plugins until they are signed with the project's first-party key, which is not in this repository. Debug builds use a key marked TEST ONLY.

## Repository layout

| Path | What is there |
|---|---|
| `app/` | The Flutter app: screens, platform code for Android (Kotlin) and iOS (Swift) |
| `packages/golpo_core/` | Library, playback, downloads and companion-text logic, without Flutter |
| `packages/golpo_plugin_host/` | The plugin sandbox (QuickJS), package verification and the host API |
| `packages/plugin_sdk/` | The plugin SDK and the documentation site builder (TypeScript) |
| `plugins/` | The first-party plugins |
| `features/` | Behaviour scenarios (Gherkin) that the test suites run |
| `openspec/` | Requirements, designs and task lists for each change |
| `docs/` | Design notes, device checklists and the plugin documentation |
| `tools/` | The gate scripts, the mock store, guardrails and CI helpers |
| `golpo.board.md` | The task board |

## How the project is developed

Requirements are written first as OpenSpec changes under `openspec/`, with scenarios that become the feature files under `features/`. `make trace` fails when a specified scenario has no test behind it. Most of the code is written by AI coding agents working one task at a time from the board, each change passing `make check` before it is merged.

How scenarios, tags, steps and the traceability check work: [docs/bdd.md](docs/bdd.md).

## Licence

Golpo is under the [MIT licence](LICENSE), and so are the plugin SDK (`packages/plugin_sdk/`) and the plugin documentation (`docs/plugins/`).

Third-party code keeps its own licence: the native code in this repository is listed in [`docs/third-party-native.md`](docs/third-party-native.md), and the app shows the notices of everything it ships under "Open-source licences".
