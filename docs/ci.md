# CI (CircleCI)

All CI is on CircleCI, in CircleCI's own Linux container: no podman, no docker, no emulator, no contexts or secrets
(owner decisions in `openspec/config.yaml`). Every job uses the Debian 12 slim image pinned by digest, installs the
pinned toolchain with `tools/ci/install-toolchain.sh` (cached by `tools/versions.env` and the checksums file), and
runs its commands as the non-root user `golpo`. The slim container has no `ps` and no browser unless a step installs one.
Performance budgets get a 50% allowance on CI through the shared helper; screenshots are compared on macOS only.
`.circleci/config.yml` is checked by `tools/ci/test/circleci-config.test.mjs` and `circleci config validate`.

## Workflows (all run on every push, unfiltered)

| Workflow | Jobs | Purpose |
| --- | --- | --- |
| `push` | `check`, `docs`, `flavour-parity` | the whole of `make check` (about 45 minutes); the browser-based docs checks; the store/open safety parity run |
| `reference-plugins` | `sdk`, `plugins`, `mock-store`, `plugin-mock-store` | the reference-plugin stages of `add-reference-plugins` D11, in parallel on small containers |

No job is in two workflows, so nothing runs twice per push. Path filtering is not used: it needs the setup-workflow
and continuation orbs (the config uses no orbs) and could hide a break in the shared SDK.

## `flavour-parity` job (add-open-distribution 1.19)

`flavour-parity` (large, same image, toolchain and caches as `check`, runs as `golpo`): `tools/ci/prepare.sh`, then
`make flavour-parity ARGS="--json /tmp/golpo-ci/flavour-parity.json"`, which runs the safety set once with the store
defines and once with the open defines and fails on any difference (`tools/flavour-parity/`). It is its own target,
outside `make check`, and its own job, in parallel with `check`; the lead also runs it at lead gates. One line per test
process is printed, so the 30 minute `no_output_timeout` is generous (about 7 minutes on a Mac). The log and the JSON
result are stored as artifacts. Golden comparisons are skipped off macOS the same way in both runs, so parity holds.

## `reference-plugins` jobs

- `sdk` (medium, plain Node): `npm ci` in `packages/plugin_sdk`, then `lint`, `typecheck`, `test:types`, `check:psl`,
  `check:engine`, `test` (vitest), `test:walkthrough`, `test:tutorial` and `check:package` (what `npm pack` would ship).
  `check:policy` needs Dart (the `check` job runs it) and `check:docs` needs a browser (the `docs` job runs it).
- `plugins` (medium, plain Node, offline): `npm ci` for the SDK and the four plugins; for LibriVox, Open Library and
  Gutenberg: `npx vitest run`, `golpo-plugin validate`, `golpo-plugin test --conformance`; for the mock-store plugin
  `npx vitest run` and `golpo-plugin validate`; then `tools/bundle-plugins.sh --check`.
- `mock-store` (medium): `make mock-store-node`, a health wait (`/healthz` with the development CA), the service
  contract tests (`npm --prefix tools/mock-store test`, every endpoint and fault), `make mock-store-node-stop` (always).
  `build/mock-store-node.log` is stored with `store_artifacts` when the job fails.
- `plugin-mock-store` (medium): `make mock-store-conformance` (starts the plain-Node store, runs the live search, source
  and account conformance of the reference plugin, stops it); the log is stored when it fails.

The mock store listens on 127.0.0.1:8443 only. The Android and iOS journeys are not in this workflow (no emulator on CircleCI).

## Build flavours (add-open-distribution 1.3)

Every app build names its flavour (`make build-android-store`, `make build-android-open`, `make build-ios-store`,
`make build-ios-open`; the unflavoured `build-android`, `build-ios` and `container-build-android` now fail with the
list of valid flavours). Task 1.3 says the bootstrap CI build jobs build `store`, but this configuration has no
Android or iOS build job yet (bootstrap-foundation 7.3 `android-build` and 7.4 `ios-build` are open), so there was
nothing to change. When they are added they run `make build-android-store` and `make build-ios-store` (and the store
APK at `APK_DEBUG_PATH_STORE` is what 7.12 stores as an artifact); the per-flavour matrix is add-open-distribution 1.12.
The `check` job's Kotlin unit tests run for both flavours when an Android SDK is present, and are skipped here today.

## Local check

`circleci config validate .circleci/config.yml` and `node --test tools/ci/test/circleci-config.test.mjs`.
Never run `circleci preflight`. A new workflow is unproven until it has run on a pushed branch.
