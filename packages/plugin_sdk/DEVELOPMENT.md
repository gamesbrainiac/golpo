# Developing the plugin SDK

For people who change this package in the Golpo repository. Plugin authors read [README.md](README.md). This file is not in the
published package.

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

`npm run check` runs lint, typecheck, `check:policy`, `check:psl`, `check:engine`, the tests and `check:package`; `make check` runs the same steps.

## Docs in the package (`golpo-plugin docs`)

The package ships the author docs twice: the built HTML in `docs-dist/` and the Markdown sources in `docs-src/` (`README.md` is the index). Both are build products that git ignores. The `prepack` step (`npm run docs:pack`) builds them from `docs/plugins/`, so `npm pack` and `npm publish` always include current docs and need no network.

Authors read them offline with `golpo-plugin docs`. It prints the absolute path of the entry page (`docs-dist/index.html`; open it in a browser) and `golpo-plugin docs --sources` prints the folder of the Markdown sources. In a checkout, run `npm run docs:pack` first. The command only reads local files.

`npm run check:package` is the offline package check, the last step of `npm run check`. It lists the package (`npm pack --dry-run --json`) and fails when the docs entry, the Markdown sources or the CLI are missing, when a secret-like file or a test fixture is included (the project template's own fixtures are allowed), or when the package is over 4 MiB packed, 12 MiB unpacked or 500 files. A CI job only needs `npm ci` and `npm run check` in this package.

## Author docs build (`docs:build`)

`npm run docs:build` turns the Markdown in `docs/plugins/` (at the repository root) into static HTML. It first compiles `src/` to `dist/`, then runs `scripts/docs-build.mjs`. The output goes to `docs-dist/` in this package, which git ignores: it is a build product.

```sh
npm run docs:build                                  # docs/plugins -> docs-dist/
npm run docs:build -- --docs <dir> --out <dir>      # any docs folder and output folder
```

Exit codes: `0` the pages were built; `1` the docs have problems, each printed as `<page>:<line>: <message>`, and nothing is written; `2` bad arguments. A page needs front matter with `title` and `targets` (the host API version, such as `"1.0"`). The build fails on a missing include, a path outside the repository, an include cycle, an unsupported Markdown construct or a broken link. Its Markdown conversion uses `markdown-it` (pinned), and the pages load no external resources. The generator is in `src/docs/`; tests are in `test/docs-build.test.ts`.

`npm run check:docs-lockstep` has two parts (`src/docs/check-lockstep.ts`). The targets part always runs: every page's front matter `targets` must equal the host API version the types declare (the highest key of `ApiMinorsUpTo` in `types/host.d.ts`, the same source the generators use; nothing hard-codes it). No page can mark itself as written for an older version. The lockstep part fails when `types/**`, `schema/manifest.schema.json` or `policy/limits.json` changed and nothing under `docs/plugins/` did; a change only to a generated reference page counts as a docs change. The rule is a pure function of the list of changed paths (`--changed <path>`, repeatable, or `git diff --name-only <base>...HEAD` with `--base <ref>` or the environment variable `GOLPO_DOCS_BASE`). With no base it says "not checked, no base given" and exits 0, and it never guesses a base. So the lockstep part only bites where a base is supplied, which is the CI pipeline; that pipeline does not exist yet, and a local `make check` does not run it.

`npm run check:docs-links` (`src/docs/check-links.ts`) checks every relative link and image in `docs/plugins/**/*.md` (includes expanded): the target must be an existing file inside the repository and a `#anchor` (same page or another Markdown page, generated pages included) must be a heading id of the target. It uses `slugOf` and `idAllocator` from `markdown.ts`, the build's own functions, so an anchor means what it means in the built page. It does not fetch external links. `check:docs-lockstep` and `check:docs-links` run as `npm run check:docs-sync`, the last segment of `check:docs`. Tests: `test/docs-lockstep.test.ts`.

`npm run check:docs-external-links` lists the external `http(s)` links (`page:line address`); with `--fetch` it requests each address and fails on an error or a status of 400 or more. It needs the network, so it is not part of `check` or `make check`. It is the command of the scheduled external link job; scheduling that job is left to the CI pipeline tasks (no CI configuration exists yet).

## Generated reference pages (`docs:gen:host`)

The pages in `docs/plugins/reference/` are generated from the SDK's sources and committed. `npm run docs:gen:host` writes `reference/host-api.md` from `types/host.d.ts` (read with the TypeScript compiler API) and `policy/limits.json`; `npm run docs:gen:host -- --check` writes nothing and exits `1` with `reference/host-api.md: generated content is out of date; run npm run docs:gen:host` when the committed page differs, which `npm run check` runs. Both take `--docs <docs/plugins dir>`; the repository root is `<docs>/../..`. Generation stops (exit `1`) when a member of `host` has no doc comment or a doc comment names a limit that `limits.json` lacks, so a new host function cannot ship undocumented. The shared plumbing (arguments, exit codes, drift report, Markdown helpers, compiler program) is `src/docs/gen-core.ts`, `gen-ts.ts` and `gen-limits.ts`; the host page is `gen-host.ts`; tests are in `test/docs-gen-host.test.ts`.

`npm run docs:gen:errors` writes `reference/errors.md`. The run-time codes come from `types/host.d.ts` (the codes, the reasons, and which reasons the `PluginError` constructor accepts, read with the compiler) and from section 5 of `packages/golpo_plugin_host/doc/host-api-v1.md` (what the host does for each code, and what each host reason means). The validation codes come from `ERROR_CODES` in `src/manifest/errors.ts`, with the meaning and the fix of each in `src/manifest/error-help.json`, and the network entry problems from `PATTERN_PROBLEMS` in `src/manifest/allowlist.ts`. Generation stops when a code has no document row, no reason meaning or no help entry, and when a source names a code the types lack, so a new code cannot ship without its behaviour and fix. The code is `src/docs/gen-errors.ts`; tests are in `test/docs-gen-errors.test.ts`.

`npm run check:docs-troubleshooting` checks `docs/plugins/guides/troubleshooting.md` against the same codes: each code needs a heading with the code in backticks (see `docs/plugins/STYLE.md`), and an entry for a code that does not exist fails. Until the guide exists the check passes with a notice, so the gate is green; it becomes strict by itself when the file appears (`--require` fails without it). It is part of `npm run check`; the code is `src/docs/check-troubleshooting.ts`.

## Public text

Everything in the package and on the docs site is read by people outside the project. `scripts/public-text.mjs` holds the rule: no
ticket ids, no names of planning documents, no internal decisions, no local paths. `npm run check:docs-public` applies it to
`docs/plugins/`, `npm run check:docs-site` to the built site and `npm run sdk-pack-check` to the packed tarball. An exception needs a
reason in that file.

## Samples, walkthrough and skill

`npm run test:walkthrough` runs the commands of `WALKTHROUGH.md` in a clean temporary folder. `npm run test:tutorial` does the same for
`docs/plugins/guides/getting-started.md` and compares each command's output with the page. `npm run check:docs` checks that the README
and the walkthrough name only commands, flags and host members that exist. `npm run sync:skill` mirrors the skill into the repository's
own folders; `npm run check:skill` fails when a mirror differs, and `npm run test:skill` runs the commands the skill names.
`test/init.test.ts` runs a new project through the CLI with the network disabled.

## Types

`types/host.d.ts` follows `packages/golpo_plugin_host/doc/host-api-v1.md`; `test/host-types-drift.test.ts` keeps the names, codes,
reasons, methods, schemes and formats equal to it. The registry of API minors is `ApiMinorsUpTo` and `HostMembersSince` (host.d.ts) and
`OptionalEntryPointsSince` (entry-points.d.ts): a new minor adds one line to each. `npm run test:types` compiles `test-types/valid/*`
(must compile, with and without `exactOptionalPropertyTypes`) and `test-types/wrong-shape/*` (every `// @wrong: <message text>` marker
must produce that error on the next line and nothing else may fail).

## Limits and shared vectors

`policy/limits.json` holds the plugin limits and ships in the package. It is generated, never
edited: `cd packages/golpo_plugin_host && fvm dart run tool/export_limits.dart` writes it (and the
host's own copy) from `lib/src/policy.dart`. `npm run check:policy` fails when it differs from the
generator's output (it needs the Dart toolchain; outside the monorepo it reports that there is
nothing to compare with and passes). `src/policy/limits.ts` loads it with typed accessors and throws
on an unknown `format` or a missing key.

`src/testing/vectors.ts` loads the language-neutral vectors in `tools/plugin-fixtures/vectors/`
(internal and test-only: they are not shipped in the package). `make setup` installs the dependencies.

`policy/public-suffix.json` is generated from the app's Public Suffix List snapshot (`node scripts/export-psl.mjs`; `npm run check:psl`
fails on drift). Setting `GOLPO_PLUGIN_VECTORS` to a directory of `[{ name, input, expectedErrors }]` files adds cases to the vector run
of `test/validate.test.ts`.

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

## Fixtures shared with the app

- `test/fixtures/sdk-signed/` is signed by the SDK and verified by the app's installer; `npm run fixtures:sdk-sample` regenerates it.
- `test/fixtures/sdk-built/` is loaded by the app's sandbox in a Dart test; `npm run fixtures:sdk-built` regenerates it.
- `test/fixtures/sdk-packed/` holds archives that the Dart installer accepts; `npm run fixtures:sdk-packed` regenerates them.
- `test/pack.test.ts` and `test/pack-unpacked.test.ts` run `verify` over the fixture packages of `golpo_plugin_host/test/fixtures/` and
  compare the codes with the indexes the Dart tests use.
- esbuild is pinned with `--save-exact`: its version is part of the promise that the same sources give the same bytes.
