# Dev container

The `Containerfile` at the repository root builds `golpo-dev`, an image with the pinned toolchain
for formatting, analysing, testing and (with the later build targets) building the Android app.
Podman only; never docker.

## Build

```sh
tools/container/build.sh          # = make container-build; podman build --format docker
podman run --rm golpo-dev flutter --version
```

Build only through this script: the Containerfile's `SHELL ["/bin/bash", "-euo", "pipefail", "-c"]` is honoured only in the docker image format (`--format docker`); podman's default OCI format ignores it with a warning and every `RUN` would run under plain `sh` without `-e`/`pipefail`.

The first build downloads several GB. Re-builds reuse the layers.

## What is inside

Debian 12 slim (pinned by digest), the pinned OpenJDK, Flutter with its Dart SDK, Android
command-line tools, platform-tools, the platform and build-tools for the pinned API level (licences
accepted), Node with npm, lefthook, gitleaks, git, make, bash and the sqlite3 shared library.
`flutter precache` fetches Android artifacts only. Analytics are off for Flutter and Dart. The
image holds no secrets, no SSH keys and no apt lists. Pub, Gradle and npm caches live under
`/home/golpo` (`PUB_CACHE`, `GRADLE_USER_HOME`, `NPM_CONFIG_CACHE`); the Android SDK at
`/opt/android-sdk` stays writable for Gradle. `GOLPO_IN_CONTAINER=1` is set.

The pinned Rust, which builds the speech recogniser of the app, is in `/opt/golpo-rust`, but only in an image made on an Intel or
AMD computer: on an Apple silicon Mac the emulation crashes on the Rust compiler, and the image is made without it. There
`make container-build-android` therefore stops with a sentence about Rust; build with `make build-android-store` on the Mac.
`make container-check` works: the tests that need the library skip.

Inside the container there is no `fvm`: `tools/lib/toolchain.sh` falls back to the bare `dart` and
`flutter` on `PATH`, so the make targets work unchanged.

## Versions: one place

- Versions: `tools/versions.env` (copied into the image and sourced in each `RUN`; the Containerfile
  holds no version number).
- Download URLs and SHA-256 values: `tools/container/checksums.txt`, one row per tool, version and
  architecture, with the vendor source of each hash. `tools/container/fetch.sh` refuses a missing
  row, an `unsupported` row, a non-https URL or a hash mismatch.
- To bump a tool: change its value in `tools/versions.env`, add the new row (with the vendor's
  published SHA-256) to `checksums.txt`, rebuild. `tools/container/test/containerfile_test.sh`
  (run by `make test`) fails when a row is missing.
- The base image digest is in the `FROM` line. The JDK comes from Debian's repository (signed by
  Debian), so its patch level follows the archive at build time. `sdkmanager` verifies the Android
  packages it installs itself.

## Architectures

| Part | linux/amd64 | linux/arm64 |
| --- | --- | --- |
| Flutter SDK | official archive | none published: unsupported |
| Android build-tools (`aapt2`, `zipalign`) | x86-64 only | none published: unsupported |
| Node, lefthook, gitleaks | yes | yes (rows in `checksums.txt`, unused) |
| Android command-line tools | Java, any | Java, any |

The image is therefore `linux/amd64` only (`FROM --platform=linux/amd64`). On an arm64 host such
as an Apple-silicon Mac, podman runs it under qemu emulation: it works but is several times slower
than native. It needs the podman machine to have the emulation handlers (the default machine does).

Measured on an Apple-silicon Mac (5 CPUs, 7.45 GiB podman machine, other jobs running):
`flutter pub get` for the whole workspace took 1m28s and `dart analyze packages/golpo_core`
2m30s inside the container, so expect `make container-check` to take several times longer than
`make check` on the host (the host path stays first-class). Known limit under emulation:
`gitleaks` crashes at start-up (Go runtime `lfstack.push` fault under qemu), so the pre-commit
secret scan must run on the host or on a native amd64 machine; `lefthook` works. The image size is
about 4.2 GB, and a build needs roughly 15 GB free in the podman machine at its peak.

## Make targets

| Target | What it does |
| --- | --- |
| `make container-build` | Builds `golpo-dev` with `tools/container/build.sh` when it is missing or when `Containerfile`, `tools/versions.env` or a file directly in `tools/container/` changed (the image label `dev.golpo.inputs-hash` holds a hash of those inputs). Unchanged inputs: no build. |
| `make container-check` | `make check` inside the container. The exit code of the inner command is the exit code of make. |
| `make build-android-store`, `make build-android-open` | Not container targets. Build the debug APK of one build flavour (add-open-distribution D1) on the host with the pinned toolchain (fvm, or plain `flutter` where fvm is absent), always with `--flavor <flavour>` and the agreeing defines of `tools/lib/flavour.sh` (store: `GOLPO_FLAVOUR=store`; open: `GOLPO_FLAVOUR=open`, `GOLPO_RELEASES_REPO`). They fail with a clear message when the Android SDK is missing, check the file is a valid APK and, when `aapt` is installed, that its application id is the flavour's (`APP_ID`, or `APP_ID_OPEN` = `APP_ID` plus `.open`), and print flavour, size, app id and path (`APK_DEBUG_PATH_STORE`, `APK_DEBUG_PATH_OPEN`). `make build-android`, or an unknown flavour (`make build-android-beta`), fails with the list of valid flavours and builds nothing. `make build-android-host` is the store build (the host build check of the task briefs). `make install-android-<flavour>` and `make run-android-<flavour>` install or `flutter run` one flavour; `make install-android` and `make run-android` without a flavour fail the same way. The two flavours have different application ids, so the open build installs beside the store build with its own data. |
| `make container-build-android-store`, `make container-build-android-open` | The same `make build-android-<flavour>` inside the container, then the APK is copied to the host at `build/container-out/<APK_DEBUG_PATH_STORE or _OPEN>` (never into the host's `app/build/`); without a flavour, or with an unknown one, it fails before podman runs. It uses two named volumes, filled from the image on first use: `golpo-android-sdk` over `/opt/android-sdk` (Gradle installs SDK packages there) and `golpo-flutter-packages` over `/opt/flutter/packages` (Flutter's Gradle plugin build and `integration_test` are Gradle projects that Gradle writes into; on the read-only root it fails with the misleading "The settings are not yet available for build", then "Configuring project ':integration_test' without an existing directory is not allowed") and a Gradle heap of 3 GB (`GOLPO_GRADLE_JVMARGS`, override it from the host), written to the container's `~/.gradle/gradle.properties`, because the project's `-Xmx8G` is more than the podman machine has. The host's `app/android/gradle.properties` is not changed. Needs network and `golpo-home`. Under emulation on Apple silicon expect a very long build: set `GOLPO_CONTAINER_TIMEOUT`. |
| `make android-smoke` | Runs the opt-in `@host` scenario "Building the APK" (`GOLPO_ANDROID_SCENARIOS=1`: a real `make build-android-store`; `GOLPO_ANDROID_SCENARIOS=container`: a real `make container-build-android-store`). Skipped, with a message, in every normal gate. The fast proof is `tools/android/test/build_android_test.sh` (fake `flutter`) and `tools/container/test/run_test.sh` (fake podman). |
| `make build-ios-store`, `make build-ios-open` | Not container targets; macOS with Xcode only. Run `tools/ios/build.sh <flavour>`: an unsigned iOS simulator debug build (`flutter build ios --simulator --debug --no-codesign` with the flavour's defines, pinned toolchain). `--flavor <flavour>` is always passed (the Xcode schemes `store` and `open`, see [flavours.md](flavours.md#ios)); a flavour whose scheme file is missing exits 14 and never falls back to the base Runner scheme. `make build-ios` or an unknown flavour fails (exit 2) with the list of valid flavours; no signing, no provisioning, no simulator boot, no install. On any other host it exits 10 at once ("iOS builds need macOS"), also in the container. Other exit codes: 11 Xcode missing or licence not accepted, 12 no iOS simulator SDK, 13 CocoaPods needed (only when `app/ios/Podfile` exists) but missing, 20 `.app` missing, 21 not a simulator build for this host's architecture, 22 `MinimumOSVersion` differs from `IOS_MIN_VERSION`, 23 the Xcode project or Podfile differs from it, 24 the built app or its Live Activity extension has another bundle id or display name than the flavour's. The app is at `IOS_SIM_APP_PATH` and the minimum iOS version is `IOS_MIN_VERSION`, both in `tools/versions.env`. Prints flavour, bundle ids (app and extension), display name, minimum iOS, size and path. |
| `make ios-smoke` | Runs the opt-in `@host` scenario "Building for the simulator" (`GOLPO_IOS_SCENARIOS=1`, a real build, minutes, macOS). Skipped, with a message, in every normal gate. "Non-macOS host" always runs (for real on Linux, with a fake `uname` on macOS). The fast proof is `tools/ios/test/build_ios_test.sh` (fake `flutter`, `uname` and Xcode tools). |
| Kotlin unit tests (in `make check`) | `tools/android/unit-test.sh` runs `./gradlew --continue :app:testStoreDebugUnitTest :app:testOpenDebugUnitTest` (the download engine's JVM tests, `app/android/app/src/test/`, for both build flavours; the count is printed per flavour and zero tests in either fails) as a suite of the test stage when an Android SDK (same lookup as `make build-android-store`) and a JDK are present, prints the test count and the names of failed tests, and fails on any failure or when zero tests ran. Without SDK or JDK (the GitHub Actions container today) it prints one `SKIPPED` line and passes. It uses `--no-daemon` (no 8 GB daemon outlives a gate; gates run side by side), `--offline` only when `~/.gradle/caches/modules-2` is warm (one online retry otherwise), and copies the git-ignored `gradlew` and wrapper jar from Flutter's cache when a clean worktree lacks them. Manual run: `bash tools/android/unit-test.sh`. Fast proof: `tools/android/test/unit_test_test.sh` (fake `gradlew`). |
| `make container-<target>` | `make <target>` inside the container, for example `make container-format`, `make container-test`. |
| `make container-shell` | A bash shell in the container on a copy of the working tree. |
| `make container-smoke` | Runs the `@host` scenario "Containerised check on a clean host" (a real `make container-check` limited to the `trace` step, with builds forbidden). It is opt-in (`GOLPO_CONTAINER_SCENARIOS=1`) and skipped, with a message, in every normal `make check`/`make bdd`, because each run needs a work volume and dependency install. Run it on demand locally; enable it in CI on a native amd64 runner. |
| `make container-clean` | Removes this working tree's `golpo-work-*` volume (and only that). |

Every target ensures the image first (`GOLPO_CONTAINER_NO_BUILD=1` turns a missing or stale image into an error instead of a build; the smoke scenario sets it). Only `podman` is ever called. When podman is missing, or its
engine is unreachable (on macOS: `podman machine start` has not been run), the target stops with a
clear message; make never starts, creates or changes the podman machine.

### What is mounted and why the host tree is never touched

A bind-mounted working tree would carry the host's `.dart_tool`, `node_modules` and build outputs
(host paths, darwin-arm64 native addons, the host's sqlite3 native asset) into a linux/amd64
container, and the container would overwrite them. So:

- The working tree is mounted **read-only** at `/src`. `tools/container/entry.sh` (runs as uid
  1000) copies the sources into the named volume `golpo-work-<12 hex of the tree's path hash>`
  mounted at `/work`. Never copied: `.git`, `.env*`, `.jev`, `.fvm`, `.claude`, `.dart_tool`,
  `node_modules`, `build`, `.gradle`, `coverage`, `local.properties`, `.flutter-plugins*`.
  Files deleted on the host are deleted in the copy; the cached directories survive.
- Dependencies are installed **inside** the container (`flutter pub get`, `npm ci` for every
  `package-lock.json`), once per distinct set of pubspec and lock files (stamp files).
- `golpo-home` (mounted at `/home/golpo`: pub, npm and Gradle caches, shared by all working trees)
  and `golpo-flutter-cache` (`/opt/flutter/bin/cache`) are named volumes, so the root filesystem can
  be read-only.
- Result: nothing a container run does can change the host tree (the mount is read-only), and the
  container never sees a host `.dart_tool` or `node_modules`. Results the host needs come out
  explicitly: `GOLPO_CONTAINER_EXPORT="<relative path>" make container-<target>`
  copies those paths to `build/container-out/` on the host (this is what `container-build-android-<flavour>` uses).
- Because there is no `.git` in the copy, scripts that need the repository's git history do not
  work inside the container.

### Container hardening

`--rm`, `--userns=keep-id:uid=1000,gid=1000` (non-root, no `--privileged`), `--cap-drop=all`,
`--security-opt=no-new-privileges`, `--read-only` root filesystem with `/tmp` on the per-tree named volume `golpo-work-<hash>-tmp` (cleared at the start of each run; a 1 GB tmpfs ran out of space during `dart test`), default
(slirp) networking only because pub, npm and Gradle download dependencies; use plain `podman run
--network none` for offline checks (task 3.5). Environment: only `GOLPO_IN_CONTAINER=1` plus an
allowlist (`GOLPO_CHECK_STEPS`, `ARGS`, `PLUGINS`, `GOLPO_GRADLE_JVMARGS`), each only when set on the host. A host-side
`GOLPO_CONTAINER_TIMEOUT=<seconds>` sets a hard limit for the whole run.

`GOLPO_IN_CONTAINER=1` makes `make bdd` skip `@host` scenarios (`tools/bdd/tags.mjs`, the Dart
runner in `packages/golpo_bdd`), which are reported as host-only.

## Measured on an Apple-silicon Mac under emulation

## Measurements (podman machine: 5 CPUs, 7.45 GiB, linux/amd64 under emulation, other jobs running)

| Step | Time |
| --- | --- |
| `make container-build` with every layer cached | under 1 minute |
| Copy of the working tree into the work volume (each run) | 10 to 30 s |
| First run on a tree: `flutter pub get` plus `npm ci` in 9 packages | about 5 minutes |
| `make container-format` (2564 files) | 92 to 160 s |
| analyze stage of `make check` | about 410 s |
| `golpo_core` `dart test` (incl. building the sqlite3 and quickjs native assets, about 9 minutes once) | 13 to 14 min |
| `golpo_plugin_host` `dart test` | 8 to 15 min |
| app `flutter test` | over 55 min and not finished |

`make container-check` did **not** finish within a 90 minute limit: format and analyze passed,
the `app` tests were still running. Expect well over two hours under emulation; a native
amd64 machine has not been measured. What fails besides slowness: tests with CPU budgets
(`cpu-limit` instead of `output-limit`), a 100 MB range-transfer test (30 s timeout), a
write-only descriptor `pread` that returns EINVAL on Linux where macOS returns EBADF, the gzip
"concatenated members" test, and `policy_test.dart` cases that expect exit 1 from `xargs` (GNU
`xargs` returns 123). These are host-versus-Linux or emulation differences in the tests, not
container plumbing; run `make check` on the host for the authoritative result.

Notes: the `no-docker` guard prints "not inside a git repository" and passes without scanning,
because the container copy has no `.git`. `make check` itself never calls `gitleaks` (only the
pre-commit hook does), so its emulation crash does not affect the targets. A C compiler is part of
the image because `golpo_plugin_host` compiles quickjs-ng in a Dart build hook (clang is what
`native_toolchain_c` looks for on Linux).

## CI: GitHub Actions runs a small set; `make check` stays local

Owner decisions of 2026-12-23 and 2026-12-26: CI does not use podman or this image at all. The full `make check`
runs locally; GitHub Actions runs only format, analysis, traceability, the plugin docs, the SDK and the mock store, and
since 2026-12-29 builds a test APK (`.github/workflows/ci.yml`, described in [`ci.md`](ci.md)). Each job starts in a container from the Debian base
digest the Containerfile uses, runs `tools/ci/install-toolchain.sh` as root (pinned Node and Flutter through
`tools/container/fetch.sh` and `checksums.txt`, versions from `tools/versions.env`, clang, `/bin/sh` as bash, user
`golpo` uid 1000; no gitleaks or lefthook because no job uses them; only the job `apk` adds the JDK and the Android SDK,
with `tools/ci/install-android.sh`) and the project commands as `golpo` with `GOLPO_IN_CONTAINER=1`. No secrets and no tokens beyond a read-only one (but for the job `prerelease`, which uses no container and none of this, see [`ci.md`](ci.md#the-releases-page)); no docker command is
ever run. The toolchain (`/opt/flutter`, `/opt/node`) is cached on `tools/versions.env` and `checksums.txt`, the pub
and npm caches on `pubspec.lock` and the lock files.

**Keeping CI and the image in step.** `tools/ci/test/toolchain_test.sh` asserts that the install
scripts hold no version number, download only through `fetch.sh` and install only apt packages
the Containerfile also installs; `tools/ci/test/no-torrent-tests.test.mjs` checks the workflow against the owner's
rule that no torrent or debrid related test runs on a hosted service.

**Goldens are compared on macOS only.** The golden PNGs are recorded on macOS and checked on
macOS (the lead gate); Linux renders text and edges differently (2 to 5 percent of pixels), so
`app/test/flutter_test_config.dart` installs a comparator (`app/test/support/golden_policy.dart`)
that SKIPS the comparison when the host is not macOS and prints one line per test file:
`goldens: comparison skipped on linux (recorded and checked on macOS)`. Nothing else is relaxed:
semantics, sizes, overflow checks and pumps in those tests still run, `--update-goldens` still
writes files, and there is no pixel tolerance. `app/test/support/golden_policy_test.dart` tests the
choice. So a green run on GitHub says nothing about pixels: look at the macOS gate for that.

**Offline npm scenarios.** "Scaffold a search plugin" and "Tutorial commands run" install the
Plugin SDK offline from the npm cache. `tools/ci/warm-npm-cache.sh` (run by `make setup` and
`tools/ci/prepare.sh`) caches the SDK's exact runtime dependencies (read from
`packages/plugin_sdk/package.json`) including the platform packages for the current os and cpu.
`sh tools/ci/test/offline-cache-proof.sh` proves it against an empty cache (needs network once,
so it is not part of `make check`).

**Reading a failed run.** Open the failed job on GitHub: the step output has the whole log and the "Result lines"
step of `static` the `PASS|FAIL <stage>` lines. A failure naming a CPU budget, a timeout or "Couldn't resolve native
function 'sqlite3_initialize'" may be load sensitivity: rerun once.

### Performance budgets: exact on the reference machine, one allowance on CI

Owner decision of 2026-12-23: "Performance budgets in tests are exact on the reference development
machine (the lead gate) and get one allowance of 50 percent on CI (`CI` set in the environment),
applied through one shared helper per language so the number lives in one place. No per-test CI
factors." A hosted CI service sets `CI=true` and its shared cores are slower, so a budget a test asserts on a
measured time (wall or CPU) is the reference value on a developer machine and 1.5 times it on CI.

- **Dart** (`packages/golpo_bdd/lib/performance_budget.dart`, import
  `package:golpo_bdd/performance_budget.dart`; the app's tests import
  `test/support/performance_budget.dart`, which re-exports it): `budget(Duration)`, `budgetOf(num)`,
  `onCi`, `ciPerformanceAllowance`.
- **TypeScript and Node** (`packages/plugin_sdk/test/support/performance-budget.mjs`, imported by
  relative path from SDK tests, plugin tests and tools tests): `budgetOf(number)`, `onCi()`,
  `ciPerformanceAllowance`.
- `CI` counts as set when it is non-empty and not `false` or `0`.

To add a budget: write the reference value (what holds on the reference machine) and wrap it, for
example `expect(sw.elapsed, lessThan(budget(const Duration(seconds: 2))))` or
`expect(ms).toBeLessThan(budgetOf(50))`. Do not read `CI` yourself and do not multiply by your own
factor: `tools/guardrails/test/performance-budget-usage.test.mjs` (part of `make check`) fails on
`process.env.CI`, `Platform.environment['CI']`, `onCi` used to scale a number, or any use of
`ciPerformanceAllowance` outside the helpers. Do not wrap functional timeouts (a `@Timeout`, a
fake-clock duration, a deadline the product enforces, an interval a test waits on): the allowance is
for measured performance only.

`GOLPO_GATE=1` (exported by `tools/check.sh`) is a separate, older loosening for several gates
sharing one machine: a test that has one picks its reference value from it first, and the CI
allowance multiplies whatever that gives.

### Running the containerised check on a native amd64 Linux machine (local, optional)

`make container-check` is the check of FND-304 and needs podman and a native amd64 machine (it is
unusably slow emulated on Apple silicon). On amd64 Linux: install podman (`apt install podman
uidmap slirp4netns`), make sure `/etc/subuid` and `/etc/subgid` have a range for your user, then
`make container-build && make container-check`. Rootless podman needs a user session; without
systemd, put `[engine]` `cgroup_manager = "cgroupfs"` and `events_logger = "file"` in
`~/.config/containers/containers.conf`.
