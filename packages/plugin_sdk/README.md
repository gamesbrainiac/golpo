# @golpo/plugin-sdk

Tools for writing Golpo plugins: types, a test harness and the `golpo-plugin` CLI.

This package is a scaffold. Only the CLI dispatcher exists: `--help` and `--version` work, and
the commands `init`, `validate`, `build`, `keygen`, `sign`, `pack`, `verify` and `test` exit with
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

`npm run check` runs lint, typecheck, `check:policy` and the tests; `make check` runs the same steps.

## Limits and shared vectors

`policy/limits.json` holds the plugin limits and ships in the package. It is generated, never
edited: `cd packages/golpo_plugin_host && fvm dart run tool/export_limits.dart` writes it (and the
host's own copy) from `lib/src/policy.dart`. `npm run check:policy` fails when it differs from the
generator's output (it needs the Dart toolchain; outside the monorepo it reports that there is
nothing to compare with and passes). `src/policy/limits.ts` loads it with typed accessors and throws
on an unknown `format` or a missing key.

`src/testing/vectors.ts` loads the language-neutral vectors in `tools/plugin-fixtures/vectors/`
(internal and test-only: they are not shipped in the package). `make setup` installs the dependencies.
