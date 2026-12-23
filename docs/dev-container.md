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
  explicitly: `GOLPO_CONTAINER_EXPORT="app/build/app/outputs/flutter-apk" make container-<target>`
  copies those paths to `build/container-out/` on the host (this is what `container-build-android`
  will use).
- Because there is no `.git` in the copy, scripts that need the repository's git history do not
  work inside the container.

### Container hardening

`--rm`, `--userns=keep-id:uid=1000,gid=1000` (non-root, no `--privileged`), `--cap-drop=all`,
`--security-opt=no-new-privileges`, `--read-only` root filesystem with `/tmp` on the per-tree named volume `golpo-work-<hash>-tmp` (cleared at the start of each run; a 1 GB tmpfs ran out of space during `dart test`), default
(slirp) networking only because pub, npm and Gradle download dependencies; use plain `podman run
--network none` for offline checks (task 3.5). Environment: only `GOLPO_IN_CONTAINER=1` plus an
allowlist (`GOLPO_CHECK_STEPS`, `ARGS`, `PLUGINS`), each only when set on the host. A host-side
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
the `app` tests were still running. Expect well over two hours under emulation; on a native
amd64 machine it is the CI path. What fails besides slowness: tests with CPU budgets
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

## CI: CircleCI runs `make container-check` on every push (FND-714)

Owner decision of 2026-12-23: the container check cannot finish on an Apple-silicon Mac (the image
is linux/amd64 only and runs emulated), so CircleCI runs it natively. The file is
`.circleci/config.yml`; one workflow, `push`, with no branch or tag filter, runs one job,
`container-check`.

**What runs on a push.** Checkout; install podman from the Ubuntu packages if the image lacks it
(plus `uidmap`, `slirp4netns`, `fuse-overlayfs`), subordinate uid/gid ranges for the CI user, a
rootless-friendly `containers.conf` (cgroupfs manager, file event log) and, because Ubuntu 24.04
can block unprivileged user namespaces, `sysctl kernel.apparmor_restrict_unprivileged_userns=0`
(a throwaway VM); restore the image cache; `make container-build`; save the image cache;
`make container-check` with `GOLPO_CONTAINER_TIMEOUT=5400` (podman kills the container after 90
minutes) and CircleCI `no_output_timeout: 30m`. No docker, no remote engine, no secrets, no
contexts, no registry login, no image push: nothing in the file needs a token.

**Machine and cost.** `machine: ubuntu-2404:current` (a VM, which rootless podman needs) with
`resource_class: large` (4 vCPU, 15 GB; Linux machine "large" is the 20 credits per minute class;
`medium` 2 vCPU / 7.5 GB is half the cost and probably too small, `xlarge` 8 vCPU / 32 GB is
double). Change only that one line to resize. Check the current rate on your plan's page.

**Cache.** `restore_cache` / `save_cache` keyed `golpo-dev-image-v1-{{ arch }}-<inputs hash>`,
where the hash is `tools/container/inputs-hash.sh` (the Containerfile, `tools/versions.env` and
`tools/container/*`). The image is stored with `podman save` to `~/image-cache/golpo-dev.tar` and
loaded with `podman load`; the loaded image keeps its `dev.golpo.inputs-hash` label, so
`make container-build` sees it as current and builds nothing. The cache is saved before the check
runs, so a failing check still leaves a warm cache. Dependency volumes (pub, npm) are NOT cached:
they are fresh each run (about 5 minutes of `pub get` and `npm ci`); caching them is possible
later but needs care about stale lock files.

**Reading a failed run.** Open the `container-check` job. The "make container-check" step shows the
whole output; the "Result lines" step prints the `PASS|FAIL <stage>` lines and the totals line.
Artifacts: `container-check/container-check.log` (the full log) and `container-out/bdd/results.json`
(the BDD result file, exported with `GOLPO_CONTAINER_EXPORT=build/bdd`). A failure that mentions
`cpu-limit`, a timeout or "Couldn't resolve native function 'sqlite3_initialize'" may be load
sensitivity: rerun the job once before digging.

**Untested until the first real run** (this was written without access to CircleCI): that podman
installs and runs rootless on the current `ubuntu-2404` image (subuid ranges, AppArmor sysctl,
cgroupfs, `--userns=keep-id:uid=1000,gid=1000`, `--read-only`; the `:Z` labels are no-ops without
SELinux); the cache save and restore of a roughly 4.6 GB tar; the run duration; whether the
CPU-budget tests and the 100 MB range-transfer test pass natively (they failed under emulation);
and the other Linux-only failures not yet seen. `circleci config validate` was not run (the CLI was
not installed here); `tools/ci/test/circleci-config.test.mjs` checks the file statically and runs
the validator when the CLI exists.

**Owner's first-run checklist.**
1. In CircleCI choose Projects, set up this repository (the config is already in the repository;
   use "use existing config", do not let it write a new one). No environment variables, contexts or
   tokens are needed.
2. Push a branch. The first run builds the image (expect roughly 15 to 30 minutes for the image)
   plus the check; later runs with unchanged image inputs skip the build. Expect the whole job
   somewhere between 30 and 90 minutes at first; the limit is 90 minutes for the check.
3. If podman fails to start, read the "Install podman" step and the first lines of the check step
   (`podman info` output is printed); tell the next agent the exact error.
4. Once green, note the duration here and consider `resource_class` and a dependency cache.
