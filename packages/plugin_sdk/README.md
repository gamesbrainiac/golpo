# @golpo/plugin-sdk

Tools for writing Golpo plugins: types, a test harness and the `golpo-plugin` CLI.

This package is being built task by task. `--help`, `--version`, `keygen`, `sign` and `validate` work; the
other commands (`init`, `build`, `pack`, `verify`, `test`) exit with code 2 and
"command not implemented yet" until their tasks land. Exit codes: 0 success, 1 the command failed,
2 usage error.

## Development

Requires Node 22.13 or later.

```sh
npm ci            # install exact dev dependencies (package-lock.json is committed)
npm test          # vitest, does not need a build
npm run lint      # eslint (typescript-eslint)
npm run typecheck # tsc --noEmit
npm run build     # compile src/ to dist/
node bin/golpo-plugin.js --version   # the bin runs dist/, so build first
```

`npm run check` runs lint, typecheck, `check:policy`, `check:psl`, `check:engine` and the tests; `make check` runs the same steps.

## Limits and shared vectors

`policy/limits.json` holds the plugin limits and ships in the package. It is generated, never
edited: `cd packages/golpo_plugin_host && fvm dart run tool/export_limits.dart` writes it (and the
host's own copy) from `lib/src/policy.dart`. `npm run check:policy` fails when it differs from the
generator's output (it needs the Dart toolchain; outside the monorepo it reports that there is
nothing to compare with and passes). `src/policy/limits.ts` loads it with typed accessors and throws
on an unknown `format` or a missing key.

`src/testing/vectors.ts` loads the language-neutral vectors in `tools/plugin-fixtures/vectors/`
(internal and test-only: they are not shipped in the package). `make setup` installs the dependencies.

## Harness engine

The harness runs plugin code in the app's own engine: `engine/golpo_qjs.wasm` is the app's sandbox
shim (`packages/golpo_plugin_host/native/golpo_qjs.c`) and the same patched quickjs-ng, compiled to
WebAssembly. `src/harness/engine.ts` (`HarnessEngine`) loads a bundle in a `worker_threads` worker
under the limits of `policy/limits.json` and calls entry points with the app's call sequence; faults
use the app's reasons (`cpu-limit`, `memory-limit`, `output-limit`, `invalid-output`, `timeout`,
`exception`, `missing-entry-point`, `runtime-error`).

The wasm is committed with `engine/provenance.json` (image digest, compiler, flags, source hashes,
SHA-256). `npm run build:engine` rebuilds it with podman (pinned Emscripten image);
`npm run check:engine` needs no compiler and fails whenever the shim, the engine sources, the
patches, the glue, the build script or the heap and stack limits changed since the build, so a
change on the app's side forces a rebuild. Details: `docs/third-party-native.md`.

## Signing (`keygen`, `sign`)

```sh
golpo-plugin keygen --out ~/keys/my-plugin.key   # private key (0600) + my-plugin.key.pub (key id)
golpo-plugin sign path/to/unpacked --key ~/keys/my-plugin.key
GOLPO_PLUGIN_KEY="$(cat ~/keys/my-plugin.key)" golpo-plugin sign path/to/unpacked   # CI secret
```

- **What is signed**: the RFC 8785 (JCS) canonical form of `manifest.json` as the app's strict
  reader decodes it, every member included, as UTF-8. The bundle and icon are bound through
  `bundle.sha256` and `icon.sha256` inside it. `sign` checks those hashes against the files beside
  the manifest, adds `"keyId"` to the manifest when it has none (rewriting it as two-space JSON),
  refuses a manifest that names another key, and writes `signature` beside it:
  `{"keyId":"ed25519:<43 base64url>","alg":"ed25519","sig":"<86 base64url>"}` (64-byte Ed25519
  signature, unpadded base64url, no newline), byte for byte what the app writes and reads.
- **Key id**: `ed25519:` + the 32-byte public key in unpadded base64url (self-certifying).
- **Key formats**: PKCS#8 PEM (what `keygen` and `openssl genpkey -algorithm ed25519` write) or the
  32-byte seed as 64 lowercase hex digits (the `--seed-file` format of
  `tools/plugin-fixtures/bin/sign_revocation_list.dart`). Encrypted PEM is not supported.
- **Key sources**: `--key <file>` or the `GOLPO_PLUGIN_KEY` environment variable holding the key
  file's contents (an empty variable counts as unset; giving both is an error). There is no
  option that takes key material: it would land in shell history and process listings.
- **Hygiene**: `keygen` creates the key with an exclusive, no-follow open and mode 0600, never
  replaces an existing file or symlink, and needs an explicit `--out`. `sign` refuses a key file
  that group or others can read or write and prints the `chmod 600` that fixes it. No output,
  warning or error contains key material (errors are fixed text plus paths, modes and key ids;
  a path that does not exist is not repeated, in case it is a key pasted where a path belongs;
  unknown options are named only when they look like option names, and their values never). Key bytes
  are handled in Buffers that are zeroed after use; this is best effort: Node keeps its own copy
  inside the KeyObject, and a key read from the environment is a string that cannot be cleared.
  Nothing is written to temporary files.
- **Windows**: POSIX modes do not exist there. `keygen` warns that the file's permissions are not
  restricted and `sign` warns that they are not checked; keep keys in a folder only you can read.
- Signing `.golpo` archives arrives with `pack` (task 1.9). Full manifest validation is `validate`
  (task 1.6); `sign` checks only what the signature depends on.
- Crypto is Node's built-in `node:crypto` (Ed25519 key generation, PKCS#8/SPKI DER, `sign(null, …)`
  are all available in the declared minimum, Node 22.13).

Agreement with the app is tested both ways: `test/sign.test.ts` runs the shared
`tools/plugin-fixtures/vectors/canonical.json` (RFC 8785 cases checked against the Dart host when
generated, and the host's canonical SHA-256 of every `manifest.json` case) and re-signs every
committed fixture package byte for byte; `test/fixtures/sdk-signed/` is signed by the SDK and
verified by the app's installer (`packages/golpo_plugin_host/test/install/sdk_signed_sample_test.dart`).
`npm run fixtures:sdk-sample` regenerates it.

## `golpo-plugin validate [path]`

Gives the verdict the Golpo app's installer gives for `manifest.json`: the same accept or reject
decision and the same error codes (`manifest.invalid-field`, `manifest.invalid-permission`, ...),
all problems in one run. `path` is the plugin directory (default: the current one) or a manifest
file. Exit code 0: valid; 1: the manifest has errors (one line each, `code  field: detail`); 2:
usage. A missing or unreadable manifest is `package.unreadable`, an oversized one
`package.too-large`, bad UTF-8 or a byte order mark `manifest.invalid-encoding`, a repeated key
`manifest.duplicate-key`. It checks the manifest only for now; bundle, icon and package checks and
the newer-API-minor warning come with later commands.

The rules are a port of the app's Dart code (`src/manifest/`), run in CI against the shared vectors
(`test/validate.test.ts`: every case of `manifest.json` and `allowlist.json`).
`src/manifest/strict-json.ts` is the strict JSON reader (duplicate keys, depth, size, number rules).
`policy/public-suffix.json` is generated from the app's own Public Suffix List snapshot
(`node scripts/export-psl.mjs`; `npm run check:psl` fails on drift), so both sides apply the same
list; the data is under the Mozilla Public License 2.0 (see
`packages/golpo_core/lib/src/plugins/psl/NOTICE.md`). Setting `GOLPO_PLUGIN_VECTORS` to a directory
of `[{ name, input, expectedErrors }]` files adds those cases to the vector run.
