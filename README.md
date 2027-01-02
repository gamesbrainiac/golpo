# Golpo

Golpo is an audiobook player for Android 8+ and iOS 16.1+, built with Flutter. It plays the audiobooks you already have, and a plugin system lets it search catalogues and download books for offline listening.

**Status: in active development. There is no release yet.** The Android app is built and tested on an emulator and one tablet. The iOS app builds for the simulator, and has not been run on a device.

## What it does

- **Library.** Import audiobooks from folders or files, organise them in folders, pick up where you left off, and back up or restore the library.
- **Player.** Chapters, speed, sleep timer, bookmarks, a play queue, lock-screen and notification controls.
- **Search and downloads.** Search every installed plugin at once and download in the background, with pause, resume, and Wi-Fi-only rules.
- **Companion texts.** Link an EPUB, MOBI or plain-text copy of a book and read along; the reader estimates where the audio is in the text. On iPhone, and on Android 13 and later, the phone's own speech recognition can listen to a few seconds of the book to find the place, if you say yes when Golpo asks; the audio never leaves the device ([how it works](docs/chapter-matching.md)).
- **Recap.** A Recap tab in the player tells you the story so far, the chapters and the people and places of what you have heard, with an AI of your own, such as Ollama or LM Studio on your computer; nothing is sent until you agree ([guide](docs/book-summaries.md)).
- **Plugins.** Catalogues and stores are plugins: JavaScript bundles that run in a sandbox with declared permissions, an allowlist of hosts, and signed packages.

### Plugins in this repository

| Plugin | What it provides |
|---|---|
| `org.golpo.librivox` | Public-domain audiobooks from LibriVox. Optionally downloads through TorBox or Premiumize with your own account key. |
| `org.golpo.gutenberg` | An example of a plugin that offers companion texts, with a frozen copy of Project Gutenberg's catalogue. Development builds have it; finished versions of Golpo never do. |
| `org.golpo.openlibrary` | Book details and covers from Open Library. |
| `org.golpo.audnexus` | Narrators, series, length and other details of audiobooks from the public Audnexus service, whose data comes from Audible's catalogue. Covers load from an Amazon server. No account. Only Golpo Open offers it; the store edition does not contain it. |
| `org.golpo.mockstore` | A reference plugin for a paid store (sign-in, credits, protected downloads). It talks only to the mock store in `tools/mock-store` and exists to prove the plugin API. |

Golpo has no integration with any commercial audiobook store and does not remove DRM.

## Writing a plugin

The plugin author documentation is at **<https://nafiulis.me/golpo/>**. Its source is in [`docs/plugins/`](docs/plugins/README.md), and the SDK (project template, test harness, conformance checks, signing) is in [`packages/plugin_sdk/`](packages/plugin_sdk).

The SDK is not on a package registry yet. Until it is, the getting-started guide shows how to build and install it from this repository.

## Two editions

The app builds in two editions from the same code. They install side by side and keep separate data; a backup moves a library from one to the other. See [`docs/flavours.md`](docs/flavours.md). How a listener will install the open edition on Android, outside a store, is in [`docs/installing-open.md`](docs/installing-open.md); no release exists yet.

| Edition | Application id | Plugins |
|---|---|---|
| Store | `me.nafiulis.golpo` | Starts without plugins and offers LibriVox and Open Library; any other plugin installs from a file, a link or a GitHub address |
| Open | `me.nafiulis.golpo.open` | LibriVox and Open Library are installed at the first start, and Audnexus is offered; any other plugin installs the same way |

## Building

This section takes you from an empty machine to Golpo running on an Android phone, such as a Pixel. You build the app yourself: there is no download yet. Plan on an hour or two the first time, mostly waiting for downloads, and about 20 GB of free disk space.

### 1. Install the tools

You need macOS or Linux. Install these first:

| Tool | Version | Notes |
|---|---|---|
| git and make | any recent | On macOS, `xcode-select --install` gives you both. |
| [FVM](https://fvm.app) | any recent | Installs the pinned Flutter (3.50.2, Dart 3.14.2) for you. On macOS: `brew install fvm`. |
| Node.js | 24.8.0 | `.tool-versions` names it, so asdf and mise pick it up. |
| JDK | 17 | For example Temurin 17. Newer JDKs are not tested. |
| Android SDK | platform 36, build-tools 36.0.0, platform-tools, NDK 28.2.13676358 | Easiest through Android Studio (SDK Manager); the command-line way is below. |

Every pinned version is in [`tools/versions.env`](tools/versions.env). You do not need Xcode, podman, lefthook or gitleaks to build for Android.

Put the Android SDK at its default place (`~/Library/Android/sdk` on macOS, `~/Android/Sdk` on Linux) or set `ANDROID_HOME` to it. If you use the command-line tools instead of Android Studio:

```sh
sdkmanager "platform-tools" "platforms;android-36" "build-tools;36.0.0" "ndk;28.2.13676358"
sdkmanager --licenses
```

If you skip the NDK, Gradle downloads it during the first build, but only after you have accepted the licences with `sdkmanager --licenses`.

### 2. Get the code and set up

```sh
git clone https://github.com/gamesbrainiac/golpo.git
cd golpo
```

Then, in the new `golpo` folder:

```sh
fvm install    # installs the pinned Flutter
make setup
```

`make setup` first runs a toolchain check. It prints one line per tool: `[ok]`, `[note]` for a tool that only some work needs, or `[FAIL]` with how to fix it. Fix the `[FAIL]` lines and run it again. Then it fetches the Dart and npm packages, which takes a minute or two, and once the Rust compiler that app builds need. It unpacks that into `~/.cache/golpo/rust` (830 MB) and changes nothing else; delete the folder to remove it.

lefthook and gitleaks are optional. With lefthook, `make setup` also installs a pre-commit hook that scans your commits for secrets. Without it, setup prints a note and still succeeds. If you install lefthook, install gitleaks too, or the hook will refuse every commit. You only need either if you plan to commit.

### 3. Build the app

```sh
make build-android-open
```

The first build downloads Gradle and the Android libraries and took about 6 minutes on a fast connection when we tried it from an empty Gradle cache, and the APK is about 200 MB. Building the other edition afterwards took under a minute. It prints the path of the debug APK, `app/build/app/outputs/flutter-apk/app-open-debug.apk`.

### 4. Put it on your phone

On the phone:

1. Open Settings, About phone, and tap "Build number" seven times to turn on developer options.
2. Open Settings, System, Developer options, and turn on "USB debugging".
3. Connect the phone to your computer with a USB cable that carries data, and tap "Allow" on the prompt that appears on the phone.

On your computer:

```sh
make install-android-open
```

`make install-android-open` builds the app if needed, installs it on the one attached phone, starts it and checks that it is running. With two devices attached, set `ANDROID_SERIAL=<serial>` first (`adb` is in the `platform-tools` folder of the Android SDK; `adb devices` lists the serials). For development with hot reload use `make run-android-open` instead.

No cable? Copy `app-open-debug.apk` to the phone any way you like, open it there and allow installs from that source when Android asks.

### What you get

- This is a debug build. It is slower than a release build and bigger, and it is meant for trying and developing, not for daily use.
- You can import audiobooks from your phone, play them, and use everything listed under "What it does" above.
- Three built-in plugins (LibriVox, Open Library and, as an example, Project Gutenberg) are installed and work. In a debug build they are signed with a key marked TEST ONLY, and release builds refuse them until the project's own key signs them. Release builds never have Project Gutenberg: for a companion text you choose a file of your own there.
- Downloads through Premiumize or TorBox need your own account and API key. Enter it in the app under Plugins, LibriVox, "TorBox API key" or "Premiumize API key". Without a key, LibriVox downloads from archive.org.

### Open and store editions

For building, you only need to know this:

- **Open** (`make build-android-open`) has LibriVox and Open Library installed at the first start, and offers Audnexus under Settings, Plugins, Add plugin.
- **Store** (`make build-android-store`) starts without plugins and offers those two under Settings, Plugins; you install each after its consent screen.

Both editions add any other plugin the same way: Settings, Plugins, Add plugin, then pick a package file, paste a link or give a GitHub address. An unsigned plugin shows "Unverified plugin" and needs the "I understand the risk" tick first.

A plugin reaches only the websites it lists, and its page under Settings, Plugins shows them. When a plugin you trust fails because a website is missing from its list, turn on "Allow any website" at the bottom of "What it can access" on that page. Golpo warns you first, because the plugin can then send anything it knows to any website: what you type into it, the books it looks up and keys you entered earlier. The choice is for that plugin only. It ends when you turn it off, when you remove the plugin, or when an update comes from a different signing key. For an unsigned plugin it ends at every update. A download that is under way when you turn it off may still finish.

They have different application ids, so both can be installed on one phone with separate data. More in [`docs/flavours.md`](docs/flavours.md).

### Adding a plugin

Build either edition, then follow [Getting started](docs/plugins/guides/getting-started.md) to write, build and sign a plugin and install it from a file or link. Step 10 of that guide covers the app side.

### Running the checks

```sh
make check                  # format, analyze, test, BDD scenarios, spec traceability
make help                   # every target
```

`make check` is the gate every change passes. It takes about 17 minutes on a recent Apple-silicon Mac. A small set of checks also runs on GitHub Actions for every push to `main`, and a test APK of the open edition is built there and added to the [releases page](https://github.com/gamesbrainiac/golpo/releases) as a pre-release; it is for trying out and is not a release (see [`docs/ci.md`](docs/ci.md#the-test-apk)).

### iPhone

There is no way to put Golpo on an iPhone yet. `make build-ios-store` makes an unsigned build for the iOS simulator (macOS with Xcode), and nothing in the repository signs or installs on a real iPhone. `make build-ios-open` makes the same for the open edition, which has its own bundle id and name; neither has been run on a device.

### Building in a container

You can build without installing Flutter, the JDK and the Android SDK, using podman (not Docker). Start a podman machine first (`podman machine init`, then `podman machine start`), then:

```sh
make container-build-android-open     # the APK appears under build/container-out/
make container-check                  # the full check inside the container
```

The image is for amd64 only. On an Apple-silicon Mac it runs under emulation and is several times slower, so prefer the host path above. The Android build in the container has failed on such a Mac, and nobody is working on that. The image is about 4.2 GB and the build needs about 15 GB free in the podman machine. Details and limits: [`docs/dev-container.md`](docs/dev-container.md).

### If something goes wrong

- **`make setup` stops with `[FAIL]`**: the line says what is missing or has the wrong version, and how to fix it.
- **"Android SDK not found"**: install it at the default place or set `ANDROID_HOME`.
- **Gradle says a licence is not accepted**: run `sdkmanager --licenses`.
- **"no device attached"** or **"unauthorised"**: check the cable, USB debugging, and the prompt on the phone.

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
