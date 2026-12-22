# Dev container

The `Containerfile` at the repository root builds `golpo-dev`, an image with the pinned toolchain
for formatting, analysing, testing and (with the later build targets) building the Android app.
Podman only; never docker.

## Build

```sh
podman build -t golpo-dev .       # or: tools/container/build.sh
podman run --rm golpo-dev flutter --version
```

The first build downloads several GB. Re-builds reuse the layers.

## What is inside

Debian 12 slim (pinned by digest), the pinned OpenJDK, Flutter with its Dart SDK, Android
command-line tools, platform-tools, the platform and build-tools for the pinned API level (licences
accepted), Node with npm, lefthook, gitleaks, git, make, bash and the sqlite3 shared library.
`flutter precache` fetches Android artifacts only. Analytics are off for Flutter and Dart. The
image holds no secrets, no SSH keys and no apt lists. Pub, Gradle and npm caches live under
`/home/golpo` (`PUB_CACHE`, `GRADLE_USER_HOME`, `NPM_CONFIG_CACHE`); the Android SDK at
`/opt/android-sdk` stays writable for Gradle. `GOLPO_IN_CONTAINER=1` is set.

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

## Running with the working tree (for the `container-*` make targets)

The user inside is `golpo`, uid and gid 1000, working directory `/work`. Rootless podman maps the
host user to root inside by default, which makes bind-mounted files unwritable for uid 1000. Use:

```sh
podman run --rm --userns=keep-id:uid=1000,gid=1000 -v "$PWD":/work:Z golpo-dev make check
```

`git` already trusts `/work` and the Flutter directory (`safe.directory`). Gradle's `-Xmx` in
`app/android/gradle.properties` is larger than a small podman machine's memory: size the machine or
override `org.gradle.jvmargs` for container builds.
