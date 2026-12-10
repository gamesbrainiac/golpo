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

`make check` runs the lint, typecheck and test steps. `make setup` installs the dependencies.
