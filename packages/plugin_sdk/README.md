# @golpo/plugin-sdk

Tools for writing Golpo plugins: types, a test harness and the `golpo-plugin` CLI.

This package is a scaffold. The CLI dispatcher and `validate` exist: `--help` and `--version` work, and
the commands `init`, `build`, `keygen`, `sign`, `pack`, `verify` and `test` exit with
code 2 and "command not implemented yet" until their tasks land.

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

`npm run check` runs lint, typecheck, `check:policy`, `check:psl` and the tests; `make check` runs the same steps.

## Limits and shared vectors

`policy/limits.json` holds the plugin limits and ships in the package. It is generated, never
edited: `cd packages/golpo_plugin_host && fvm dart run tool/export_limits.dart` writes it (and the
host's own copy) from `lib/src/policy.dart`. `npm run check:policy` fails when it differs from the
generator's output (it needs the Dart toolchain; outside the monorepo it reports that there is
nothing to compare with and passes). `src/policy/limits.ts` loads it with typed accessors and throws
on an unknown `format` or a missing key.

`src/testing/vectors.ts` loads the language-neutral vectors in `tools/plugin-fixtures/vectors/`
(internal and test-only: they are not shipped in the package). `make setup` installs the dependencies.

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
