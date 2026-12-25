# @golpoaudio/plugin-sdk

Tools for writing Golpo plugins: types, a test harness and the `golpo-plugin` CLI.

This package is being built task by task. `--help`, `--version`, `init`, `build`, `keygen`, `sign`, `validate`, `pack`,
`verify` and `test --conformance` work; `test` without `--conformance` exits with code 2 and "only the conformance suite
is available so far" until its task lands. Exit codes: 0 success, 1 the command failed, 2 usage error.

## Build a search plugin

[WALKTHROUGH.md](WALKTHROUGH.md) builds a search plugin from an empty folder: `init`, `validate`, `build`,
`test --conformance`, `keygen`, `pack --sign` and `verify`. `npm run test:walkthrough` runs its commands in a clean
temporary folder, `npm run test:tutorial` does the same for `docs/plugins/guides/getting-started.md` and compares each command's
output with the page, and `npm run check:docs` checks that the README and the walkthrough name only commands, flags and host
members that exist.

## Skill for AI agents

`skills/golpo-plugin/SKILL.md` is a skill for an agent that writes a plugin. The package ships it, `golpo-plugin init` copies it into the new project's `.claude/skills/golpo-plugin/` and `.agents/skills/golpo-plugin/`, and `npm run sync:skill` mirrors it into the repository's own folders (`npm run check:skill` fails when a mirror differs; `npm run test:skill` runs the commands the skill names in a fresh project, offline).

## Starting a plugin (`init`)

```sh
golpo-plugin init org.example.books                  # id from the directory name, name "Books"
golpo-plugin init books --id org.example.books --name "Example Books"
```

`golpo-plugin init <directory> [--id <id>] [--name <name>] [--capabilities search]` creates a search plugin project
from `templates/default/` in this package: `manifest.json` (capability `search`, network domain `books.example.org`),
`src/index.ts` (`definePlugin` with `search` and `getDetails` calling `host.fetch`), `src/golpo-grants.d.ts` (the grants
the types read), `fixtures/sample.json` (the recorded answers to those two requests), `conformance.json` (the sample
query `dune`), `package.json` (scripts `validate`, `build`, `test`, `pack`, `sign`), `tsconfig.json`, `README.md`,
`.gitignore` and the agent skill (`.claude/skills/golpo-plugin/`, `.agents/skills/golpo-plugin/`). Then, in the project directory, `npm run validate`, `npm run build` and `npm run test` pass with no
network access and no `npm install`.

- The id is checked with the manifest validator (the app's rules): an invalid id is refused with the
  `manifest.invalid-field` error for `id` and the same exit code as a failed validation. Without `--id` the directory name
  is the id, so a name such as `My Plugin` needs `--id`. The name defaults to the last id segment, capitalised.
- A directory that exists and is not empty is refused and nothing is written. An empty one is used. Files are created
  with exclusive open, so `init` never overwrites or deletes anything.
- `--capabilities` takes `search` only; the template is the only one so far.
- Exit codes: 0 created, 1 refused (invalid id or name, non-empty directory, I/O error; nothing written), 2 usage.
- The project refers to the SDK by its package name, `@golpoaudio/plugin-sdk`, as a `devDependency`. The scripts call
  `golpo-plugin` (from `node_modules/.bin`) and `tsconfig.json` has no `paths`, so the project holds no path of the machine
  that ran `init`. Install it with `npm install --save-dev @golpoaudio/plugin-sdk`. The package is not on npm until the first release
  (`docs/plugins/publishing-the-sdk.md`): until then, install it from a package file with
  `npm install --save-dev <file>.tgz` (see `docs/plugins/guides/getting-started.md`).
- `test/init.test.ts` scaffolds into a temporary directory and runs `validate`, `build` and `test --conformance` on it
  through the CLI, with the network disabled (proxies, `fetch`, sockets and DNS fail if used).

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

`npm run check:docs-lockstep` has two parts (`src/docs/check-lockstep.ts`). The targets part always runs: every page's front matter `targets` must equal the host API version the types declare (the highest key of `ApiMinorsUpTo` in `types/host.d.ts`, the same source the generators use; nothing hard-codes `1.0`). No page can yet mark itself as written for an older version, since 1.0 is the only minor. The lockstep part fails when `types/**`, `schema/manifest.schema.json` or `policy/limits.json` changed and nothing under `docs/plugins/` did; a change only to a generated reference page counts as a docs change. The rule is a pure function of the list of changed paths (`--changed <path>`, repeatable, or `git diff --name-only <base>...HEAD` with `--base <ref>` or the environment variable `GOLPO_DOCS_BASE`). With no base it says "not checked, no base given" and exits 0, and it never guesses a base. So the lockstep part only bites where a base is supplied, which is the CI pipeline; that pipeline does not exist yet, and a local `make check` does not run it.

`npm run check:docs-links` (`src/docs/check-links.ts`) checks every relative link and image in `docs/plugins/**/*.md` (includes expanded): the target must be an existing file inside the repository and a `#anchor` (same page or another Markdown page, generated pages included) must be a heading id of the target. It uses `slugOf` and `idAllocator` from `markdown.ts`, the build's own functions, so an anchor means what it means in the built page. It does not fetch external links. `check:docs-lockstep` and `check:docs-links` run as `npm run check:docs-sync`, the last segment of `check:docs`. Tests: `test/docs-lockstep.test.ts`.

`npm run check:docs-external-links` lists the external `http(s)` links (`page:line address`); with `--fetch` it requests each address and fails on an error or a status of 400 or more. It needs the network, so it is not part of `check` or `make check`. It is the command of the scheduled external link job; scheduling that job is left to the CI pipeline tasks (no CI configuration exists yet).

## Generated reference pages (`docs:gen:host`)

The pages in `docs/plugins/reference/` are generated from the SDK's sources and committed. `npm run docs:gen:host` writes `reference/host-api.md` from `types/host.d.ts` (read with the TypeScript compiler API) and `policy/limits.json`; `npm run docs:gen:host -- --check` writes nothing and exits `1` with `reference/host-api.md: generated content is out of date; run npm run docs:gen:host` when the committed page differs, which `npm run check` runs. Both take `--docs <docs/plugins dir>`; the repository root is `<docs>/../..`. Generation stops (exit `1`) when a member of `host` has no doc comment or a doc comment names a limit that `limits.json` lacks, so a new host function cannot ship undocumented. The shared plumbing (arguments, exit codes, drift report, Markdown helpers, compiler program) is `src/docs/gen-core.ts`, `gen-ts.ts` and `gen-limits.ts`; the host page is `gen-host.ts`; tests are in `test/docs-gen-host.test.ts`.

`npm run docs:gen:errors` writes `reference/errors.md`. The run-time codes come from `types/host.d.ts` (the codes, the reasons, and which reasons the `PluginError` constructor accepts, read with the compiler) and from section 5 of `packages/golpo_plugin_host/doc/host-api-v1.md` (what the host does for each code, and what each host reason means). The validation codes come from `ERROR_CODES` in `src/manifest/errors.ts`, with the meaning and the fix of each in `src/manifest/error-help.json`, and the network entry problems from `PATTERN_PROBLEMS` in `src/manifest/allowlist.ts`. Generation stops when a code has no document row, no reason meaning or no help entry, and when a source names a code the types lack, so a new code cannot ship without its behaviour and fix. The code is `src/docs/gen-errors.ts`; tests are in `test/docs-gen-errors.test.ts`.

`npm run check:docs-troubleshooting` checks `docs/plugins/guides/troubleshooting.md` against the same codes: each code needs a heading with the code in backticks (see `docs/plugins/STYLE.md`), and an entry for a code that does not exist fails. Until the guide exists the check passes with a notice, so the gate is green; it becomes strict by itself when the file appears (`--require` fails without it). It is part of `npm run check`; the code is `src/docs/check-troubleshooting.ts`.

## Conformance suite (`golpo-plugin test --conformance`)

`golpo-plugin test --conformance [path] [--json] [--no-build] [--fixtures <dir>] [--config <file>]` tells you, before you
install a plugin in the app, whether it behaves the way the app's gateway requires for each capability its manifest
declares (and only those). It builds the plugin (unless `--no-build`), loads the bundle in the harness engine with the mock
host, calls the entry points the way the gateway does (`search(query, null)` for the first page, `acquire(id, 'credit',
{ confirmationToken })`, `pullProgress(null)`) and judges the answers with ports of the app's own rules.

Per capability (`search`, `source`, `account`, `metadata`, `progress-sync`, `texts`) the checks have stable ids:

| Check | What it holds the plugin to |
| --- | --- |
| `<capability>.entry-points` | every entry point of the capability is exported |
| `<capability>.result-shape` | each result passes the app's contract validator; a rejection (`invalid-output`, `invalid-descriptor`, `unsupported-cipher`) fails, data the app would drop or cut (a bad field, an item without a title, a list over its limit) is a warning |
| `<capability>.error-taxonomy` | failures are `host.PluginError` with `auth-required`, `not-entitled`, `rate-limited` or `network`; a thrown string or `Error`, an unknown code or the `plugin-fault` code are what the app records as `plugin-fault` reason `exception`; reasons and `retryAfterSeconds` the app discards warn |
| `<capability>.limits` | no CPU, deadline, heap or result-size fault |
| `search.stable-ids`, `search.paging`, `texts.stable-ids`, `texts.paging` | the same query gives the same ids; a page token returns the next page, never a repeat or a loop |
| `texts.dropped-items` | the app drops no item or format entry: a malformed item dropped beside good ones, an unknown or repeated format entry removed from its text, are warnings (with how many and why); a page the app drops every item of fails |
| `texts.format-request` | a format the text does not offer (`texts.notOffered` in `conformance.json`) is answered `not-entitled` reason `not-found`; a descriptor for another format fails (`format-mismatch`), one for the unoffered format itself warns |
| `texts.fresh-descriptor` | a text descriptor does not expire inside the app's 60 s refresh margin |
| `texts.rate-limit` | a 429 scenario of `conformance.json` is reported as `rate-limited` with `retryAfterSeconds` (a missing, negative or non-finite one warns: the app waits 60 s; one over 3600 is capped); other mappings fail on `texts.error-taxonomy` |
| `source.fresh-descriptor` | a descriptor does not expire inside the app's 60 s refresh margin |
| `account.sign-in`, `account.sign-out` | `signIn` opens the sheet on a `permissions.signIn` host and leaves the account signed in; after `signOut` and the wipe of secure storage the app performs, `getAccount` says signed out |
| `account.acquire-idempotency`, `account.acquire-requires-token` | repeating `acquire` with one confirmation token sends the same charging request; a call with no token does not charge |
| `bundle.load`, `bundle.fixtures`, `bundle.host-members` | the bundle evaluates; every `host.fetch` request is answered by a fixture; no host member is used that the manifest does not grant |

Inputs: the plugin directory (`manifest.json` and its bundle), `fixtures/` for the answers to `host.fetch` (the suite never uses
the network) and an optional `conformance.json` beside the manifest with sample queries, ids and expected errors (format in
`src/conformance/config.ts`; without it generic samples are used). Output: a report on stdout, one line per check (`PASS`, `FAIL`,
`SKIP`) with what to fix, or `--json`. Exit code 0 when every check passed (warnings do not fail), 1 when a check failed, 2
when the suite could not run (usage, invalid manifest, build failure, stale bundle, unreadable fixtures or configuration).
For `texts`, `conformance.json` has `texts.query` (`text`, optional `author` and `language`, sent the way the gateway sends them, the language in
canonical BCP 47 form), `texts.pages`, `texts.downloads` (`[{ "id", "format" }]` with `epub`, `mobi` or `txt`; by default the first format of the first
text found) and `texts.notOffered` (`{ "id", "format" }`, a format that text lacks; the plugin's fixtures answer it with the store's 404). Rate-limit
mapping is judged from an `errors` scenario with `expect.code` `rate-limited` for `searchTexts` or `getTextDownload` whose fixture answers 429.
A texts-only plugin needs no other entry point: only `searchTexts` and `getTextDownload` are required and called. The reference texts-only
plugin and its fixtures are `test/fixtures/texts-reference/`; `test/conformance-texts.test.ts` derives the broken variants from it.
What it cannot check: cancellation (the harness has no cancel), the app's per-entry-point back-off and the
offline short-circuit (they happen before the plugin is called), the sign-in sheet's page and cookies, a real
store's idempotency (fixtures answer the same way each time, so the suite compares the charging requests the plugin
sends, not what a store does with them), secrets in logs (the mock log redacts registered secrets, as the app does, so
a leak cannot show), data a plugin hides from its sample calls (only the calls the samples and fixtures reach are
judged) and wall-clock deadlines beyond the first fault of a call.
The same suite is the API `runConformance`; the result validators are `validateSearchResult` and friends, held to the app's by the shared
vectors `tools/plugin-fixtures/vectors/contracts.json`.

## Types for plugin authors (`types/`)

`types/host.d.ts` describes host API 1.1 (1.0 plus `host.settings.secret`) as `packages/golpo_plugin_host/doc/host-api-v1.md`
does: `host.apiVersion`, `fetch` (options, answer, the `User-Agent` rule), `storage`, `secureStorage`,
`auth` (`openSignIn`, `callbackUrl`), `settings`, `log` and `PluginError` (closed unions of codes and
reasons, `retryAfterSeconds`). `types/contracts.d.ts` has the shapes a plugin returns (search page, item,
details with `sampleUrl` and `sizeBytes`, account summary, acquire result, download descriptor with
`contentKey`, metadata candidates, progress entries, texts). Values that cross the bridge are typed
`JsonValue`: a `Date`, `Map`, function or `undefined` where JSON is required is a compile error (use `type`
aliases, not `interface`, for your own JSON shapes).

A member the manifest does not grant does not exist at run time, and its type says why: `host.fetch` needs a
network domain, `host.secureStorage` needs `permissions.secureStorage`, `host.auth` needs the `account`
capability. A project states what its manifest grants once, by merging into the global interface:

```ts
declare global {
  interface GolpoHostGrants { network: true; secureStorage: true; account: true }
}
```

(`Host<G>` is the same type for code that takes a host parameter.) `package.json` points `types` and
`exports` at `types/index.d.ts` (also `./host`, `./contracts`, `./entry-points` and `./plugin`).

### `definePlugin` and the entry points (`types/entry-points.d.ts`)

```ts
import { definePlugin } from '@golpoaudio/plugin-sdk';

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search', 'account'],
    permissions: { network: ['api.example.org', 'login.example.org'], secureStorage: true, signIn: ['login.example.org'] },
  },
  {
    async search(query, page) { /* ... */ },
    async getDetails(id) { /* ... */ },
    async signIn() { /* ... */ },
    async signOut() { /* ... */ },
    async getAccount() { /* ... */ },
    async acquire(id, method, { confirmationToken }) { /* ... */ },
  },
);
```

The first argument repeats the parts of the manifest that decide the types (`apiVersion`, `capabilities`,
`permissions.network`, `permissions.secureStorage`, `permissions.signIn`); the second is the entry points.
`checkDeclaration(declaration, manifest)` names every difference between the two. `golpo-plugin build` cannot call
it, because reading the declaration out of a bundle means running the plugin; the harness-based `golpo-plugin test`
(REF-114) loads the bundle and can read it from `DECLARATION_KEY` on the default export, which is where the one-line
call goes.

- The entry points of every declared capability are required (the table of host-api-v1.md section 2, kept equal
  by `test/host-types-drift.test.ts`; API 1.0 has no optional entry point). An entry point of a capability that is not
  declared is a compile error whose message names the capability (`RequiresCapability<"account">`).
- `apiVersion` picks the members of that API minor. The registry is `ApiMinorsUpTo` (host.d.ts: which minors a minor
  includes), `HostMembersSince` (host.d.ts) and `OptionalEntryPointsSince` (entry-points.d.ts). A later minor adds one
  line to each; a plugin declaring an earlier minor then gets `NotInApiMinor<"member", "1.1", "1.0">` on use. 1.1 is
  the latest minor and added only `host.settings.secret` (not an entry point); the type tests
  (`test-types/*/define-*minor*`) may prove the mechanism with a TEST ONLY pretend minor, added by module
  augmentation; nothing of it is in the shipped types.
- A global cannot depend on a function call, so the project states the grants once in a `.d.ts`
  (`interface GolpoHostGrants { apiVersion: '1.0'; network: true; secureStorage: true; account: true }`) and
  `definePlugin` checks the statement against the declaration, naming what to add when they differ. It also checks
  that `permissions.signIn` is a non-empty list with `account` and absent without it. `HostFor<D>` is the `host` type
  of a declaration.
- Results are checked structurally. An error in a returned value is reported on the entry point's name, because the
  whole function mismatches; annotate the return type (`Promise<SearchPage>`) to get it on the property and to catch
  a misspelt extra key.
- `acquire(id, method, options)`: `method` is `'credit'`, `options` is exactly `{ confirmationToken: string }`.

#### The `texts` capability

A plugin that finds free companion texts (EPUB, MOBI or plain text) declares `texts` and implements both
`searchTexts(query, page)` and `getTextDownload(id, format)`. `texts` stands alone: no `search` or `source` is needed, and
neither of those entry points may be given without its own capability. The network rules are unchanged (the
descriptor URL must be on `permissions.network`). Types: `TextSearchQuery` (`text`, `author?`, `language?`), `TextSearchPage`,
`TextItem` (`id`, `title`, `authors`, `language?`, `formats`; no `availability` or `price`), `TextFormatOffer` (`format`
is a `TextFormat`: `'epub' | 'mobi' | 'txt'`; `sizeBytes?`; `label?` of at most 100 characters) and `TextDownloadDescriptor`
(one `file` with `url`, `sizeBytes?` of 1 to 100 MiB, `sha256?`, `headers?`; the requested `format`; no `contentKey`). Throw
`host.PluginError('not-entitled', message, { reason: 'not-found' })` from `getTextDownload` for a format the text does not
offer. The example below is `test-types/valid/define-texts/plugin.ts`, compiled by `npm run test:types`:

```ts
export default definePlugin(
  { apiVersion: '1.0', capabilities: ['texts'], permissions: { network: ['texts.example.org'] } },
  {
    async searchTexts(query, page) {
      return {
        items: [{ id: 't1', title: 'A Text', authors: ['An Author'], formats: [{ format: 'epub', sizeBytes: 1000 }, { format: 'txt' }] }],
      };
    },
    async getTextDownload(id, format) {
      return { file: { url: 'https://texts.example.org/' + id + '.' + format, sizeBytes: 1000 }, format };
    },
  },
);
```

`npm test -- types` runs the drift test (the text shapes against `host-api-v1.md` sections 4.9 and 4.10) and the type-test
projects whose name contains `texts` (`node scripts/test-types.mjs --only texts`).

At run time `definePlugin` (`src/plugin/define-plugin.ts`) checks the declaration (a string `apiVersion` like `1.0`,
known capabilities once each, `permissions.signIn` with `account` only) and that every required entry point is a
function, throws a `TypeError` while the bundle loads otherwise, and returns its second argument. The declaration
stays on it under `Symbol.for('golpo.plugin.declaration')`, not enumerable. The module imports nothing and uses no Node
API: it is the whole of the SDK that is in a plugin bundle.

### Which module a specifier names

`@golpoaudio/plugin-sdk` has `types` and a `default` condition: `dist/index.js`, the Node API (harness, CLI commands,
bundler, `definePlugin` and `checkDeclaration`), for a Node `import` such as a test of your plugin that runs its
source under Node. `@golpoaudio/plugin-sdk/plugin` is `dist/plugin/index.js`, the `definePlugin` part alone. Plugin
bundles never contain either: `golpo-plugin build` bundles `src/plugin/define-plugin.ts` for both specifiers (one copy),
so the sandbox gets the real `definePlugin` and none of the Node code. The two specifiers have the same types.

`npm run test:types` compiles `test-types/valid/*` (must compile, with and without
`exactOptionalPropertyTypes`) and `test-types/wrong-shape/*` (every `// @wrong: <message text>` marker must
produce that error on the next line and nothing else may fail), and fails if either side is empty or
missing. `test/host-types-drift.test.ts` (part of `npm test`) keeps the member names and their grants, the
error codes and reasons, the fetch methods, the content key schemes and the text formats equal to the
document.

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

## Mock `host.fetch` and fixtures

`src/harness/mock-fetch.ts` (`MockFetch`) is the harness's `host.fetch`: plug `mock.onHostCall` and
`MOCK_FETCH_MEMBERS` into `HarnessEngine.load`. It never touches the network by default. A request is
first checked with the app's rules (arguments, header and method rules, https, the allowlist, port 443,
redirect re-checks and limits, with the app's error codes and reasons), then answered from the `*.json`
files of the fixture directory (`{ "format": 1, "fixtures": [ { "request": { "method", "url", "headers"?,
"body"? }, "response": { "status", "headers"?, "body"? } | "failure": { "reason" } } ] }`; bodies are text,
`{ "base64" }`, `{ "json" }` or, in requests, `{ "form" }`). A fixture matches on method, host, path, the
query as a set, the headers it lists and, when present, the body; `[REDACTED]` matches any value. Fixtures for
one request play in file order, then the last repeats. A request with no fixture rejects the plugin's promise
with `plugin-fault` reason `no-fixture`, and `assertNoUnmatched()` throws a diagnostic (the request with
secrets removed, the closest fixtures and why each did not match), so a test fails even when the plugin
swallows the error.

Record mode (the `record` option, which `recordModeRequested` sets for `GOLPO_RECORD=1`; `golpo-plugin test` has no record flag) performs the real
requests with Node's fetch under the same rules, follows redirects hop by hop, and writes one fixture file
per request with secrets replaced by `[REDACTED]`: credential headers (`Authorization`, `Cookie`,
`Set-Cookie`, `Proxy-Authorization`, `X-Api-Key`, names containing token, secret, password or credential),
token-like query parameters, form and JSON body fields, and any value passed as `secrets`, in every
spelling, also wherever a server echoes them. It refuses to run when `CI` is set unless
`GOLPO_RECORD_ALLOW_CI=1` (the scheduled re-recording job). Its default transport (`vettedTransport`,
REF-113) applies the app's address rule before connecting: every address the name resolves to must be
public (`address-not-allowed` otherwise, `dns-failed` without one) and the socket connects only to a vetted
address, so plugin code cannot reach the author's loopback or local network through an allowlisted name.
Not simulated in replay: the plugin's cookie jar, the 20 second deadline and the six-request concurrency
limit (a fixture can fail with `timeout`), and the address checks (replay resolves nothing).

## Mock host (`MockHost`)

`src/harness/mock-host.ts` (`MockHost`, REF-113) is the whole `host` of one plugin, built from its manifest
as the app builds it: `new MockHost({ manifest, fixturesDir?, clock?, settings?, secrets? })`, then
`MockHost.load(bundle, { entryPoints })` (or `HarnessEngine.load(bundle, { ...MockHost.engineOptions(), ... })`).

- Members: the app's grant table (`HOST_API_MEMBERS`, `grantHostMembers`): `apiVersion`, `PluginError`,
  `log.*`, `storage.*` and `settings.*` for every plugin; `fetch` only with a `permissions.network`
  domain; `secureStorage.*` only with `permissions.secureStorage: true`; `auth.openSignIn` and
  `auth.callbackUrl` only with the `account` capability. A member that is not granted is `undefined` on
  `host`. Another API major or a newer minor throws `IncompatibleApiError` (the app refuses the plugin).
- `host.fetch`: `MockFetch` above, from the manifest's allowlist.
- `host.storage` (`FakeStorage`), `host.secureStorage` (`FakeSecureStorage`), `host.settings`
  (`FakeSettings`): the app's key and value rules, quotas (an entry counts key bytes + the host's compact
  JSON bytes + 64; 1 MiB and 1000 entries; secure storage 32 entries of 8 KiB), error codes and reasons.
  Seed with `seed`/`setValues`, inspect with `snapshot`/`usedBytes`; make the keychain `locked` or
  `unavailable` with `setState` or `lockUntil(time)`. Nothing persists between runs; two hosts share
  nothing.
- `host.log` (`MockLog`): entries formatted as the app records them (JSON messages, `[fields omitted]`,
  truncation, 200 per call), with secure-storage values, `Authorization`/`Cookie` values sent with
  `host.fetch` and declared `secrets` redacted; `MockHost.log.entries` / `lines()`.
- `MockHost.calls`: every host call and its outcome. `auth.openSignIn` rejects with `auth-required` reason
  `sign-in-unavailable` unless the test passes `openSignIn`.
- Clock (`MockClock`, default start 2026-01-01T00:00:00Z; `advance`, `set`): the plugin's own `Date`
  inside the engine, log time stamps and `lockUntil` read it and never real time. It does not move the
  engine's CPU budget, the load and call deadlines or record mode's network deadline, which stay real.

Every rule is checked against the app with the shared vectors (`host-services.json`, `fetch-safety.json`)
in `test/mock-permissions.test.ts`.

## Bundling (`build`)

```sh
golpo-plugin build [path] [--entry <file>] [--out <file>]
```

`path` is the plugin directory (default: the current one) or its `manifest.json`. The entry module is
`--entry` (relative to the current directory) or the first of `src/index.ts`, `src/index.mts`,
`src/index.js`, `src/index.mjs`, `index.ts`, `index.js`. The bundle is written beside the manifest
under `bundle.file` (or `--out`, which also updates `bundle.file`) and `bundle.sha256` is set to the
SHA-256 of exactly those bytes. Exit codes: 0 built, 1 failed (nothing written), 2 usage. Failures print
`  <code>  <file>:<line>:<column>: <detail>`, every problem in one pass, on stderr.

- **Manifest first**: the manifest is validated with the same rules and codes as `validate`
  (a missing or empty `bundle.sha256` is fine, it is what `build` fills in); an invalid plugin is not built.
- **Bundle shape**: the app evaluates the bundle once as a strict classic script and requires every entry
  point to be an own data property of the global object holding a function. So the output is
  `"use strict";` plus an IIFE (no top-level `var`s) that ends by defining each named export of the entry
  module and each member of its `export default { ... }` object on `globalThis`
  (`export default definePlugin(declaration, { search, getDetails })` works; `definePlugin` from `@golpoaudio/plugin-sdk`
  is the run-time module `src/plugin/define-plugin.ts` bundled in by `build`, so the SDK itself, which uses Node,
  is never bundled).
  A name exported twice, or one that already exists on `globalThis`, throws when the bundle loads.
  This differs from the design's wording "IIFE-free ES script": an ES module with `export` is a syntax
  error in a classic script, and a bare IIFE would hide the entry points.
- **esbuild** is pinned to **0.28.2** (released 2026-08-08, more than 14 days before it was chosen) with
  `--save-exact` in `dependencies` (the CLI needs it at run time; it is loaded only when `build` runs).
  The version is part of the determinism promise: another esbuild release may print different bytes, which
  is why `package-lock.json` is committed and a test pins the installed version to the one in
  `package.json`. Settings: `bundle`, `format: iife`, `platform: neutral`, `target: es2020`,
  `charset: ascii`, `legalComments: none`, no source maps, no minification, no splitting, no externals,
  `packages: bundle`, `nodePaths: []`, `conditions: [module]`, `mainFields: [module, main]`,
  `define: { process.env.NODE_ENV: "production" }` and nothing else from the environment.
  Your `tsconfig.json` is honoured as esbuild reads it (paths, JSX, class-field semantics).
- **Determinism**: the same sources, the same esbuild version and the same relative layout give
  byte-identical output whatever the project's absolute path, the working directory, the time, the
  locale, the file creation order or the OS (the tests build one project in differently named and
  differently nested directories and compare bytes). The project directory is resolved through symlinks,
  paths in the bundle's comments are relative to it with `/`, and problems are reported in a fixed order.
- **Banned imports** (`build.banned-import`, found while esbuild resolves, with the importing file and line):
  Node.js built-ins with or without `node:` (the running Node's `module.builtinModules`, plus any
  `node:` specifier), and anything with a URL scheme (`https:`, `data:`, `npm:`, `bun:`, `file:`).
  A bare name that is also a built-in (`events`) is the built-in; import `events/` for the npm package.
  Also reported: bare imports that do not resolve (`build.unresolved-import`), and `import(x)` or
  `require(x)` whose argument is not a single string literal (`build.dynamic-import`). Dynamic
  `import('./x.js')` with a literal is bundled and leaves no `import()` in the output. Dependencies are
  checked like your own files.
- **eval checks** (`build.eval`) are a courtesy to authors, not the security boundary: the app's sandbox
  removes or blocks `eval` and `Function` at run time whatever the bundle contains. They run on a token
  stream, so strings, comments, template text and regular expressions never trigger them. Detected:
  any use of the identifier `eval` (calls, `(0, eval)(...)`, aliases, `globalThis/window/self/global.eval`
  with `.`, `?.` or a string-literal `["eval"]`, escaped spellings such as `ev\u0061l`), `new Function`,
  `Function(...)`, `globalThis.Function`, `x.constructor.constructor(...)`, and `setTimeout`/`setInterval`
  with a string or template literal as the code. Not detected: `const F = Function; F(...)`, computed
  names such as `["ev" + "al"]`, other `.constructor(...)` chains, `Reflect.get(globalThis, "eval")` and
  anything assembled at run time. Methods, properties and keys that merely are named `eval` on your own
  objects (`obj.eval()`, `{ eval: 1 }`, `class { eval() {} }`) are allowed. esbuild's own `direct-eval`
  warning is promoted to the same error as a backstop.
- **Size limit** (`package.too-large`): the bundle may not exceed `package.maxPackageBytes` from
  `policy/limits.json` (5 MB = 5242880 bytes; the policy has no separate bundle limit). The message gives
  the actual size and the limit.
- **Manifest and signatures**: only `bundle.file` and `bundle.sha256` change, with every other member and the
  key order kept, written as two-space JSON with a trailing newline (the form `sign` writes); a manifest
  that is already current is not rewritten, so its formatting survives. The bundle and manifest are written
  through temp files and renames (the first rename is undone if the second fails), and a failed build
  changes nothing. If the hash changes while a `signature` file sits beside the manifest, the build keeps the
  file and warns that it is stale: run `golpo-plugin sign` again.
- `test/fixtures/sdk-built/` is a sample built by this command; `npm run fixtures:sdk-built` regenerates it, a test fails when it is stale,
  and `golpo_plugin_host/test/runtime/sdk_built_sample_test.dart` loads it in the real QuickJS sandbox.
- `build` is asynchronous: use `runAsync()` from `src/cli.ts`; the synchronous `run()` answers exit code 2.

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

## Packing and verifying (`pack`, `verify`, `sign <file>.golpo`)

```sh
golpo-plugin pack [path] [--out <file>] [--allow-unsigned] [--sign [--key <file>]]
golpo-plugin pack [path] --unpacked --out <dir> [--allow-unsigned] [--sign [--key <file>]]
golpo-plugin verify <file.golpo | directory> [--allow-unsigned]
golpo-plugin sign <file.golpo> [--key <file>]
```

The archive code is a port of the app's installer (`archive_reader.dart`, `package_verifier.dart`):
`verify` gives the app's verdict and error codes for any file, and a package `pack` writes passes the
app's real installer (`golpo_plugin_host/test/install/sdk_packed_sample_test.dart`). It uses Node
built-ins only (no new dependency).

- **Layout** (`src/package/archive.ts`): a plain single-disk zip holding `manifest.json`, the bundle and
  the icon the manifest names, and `signature` when there is one, in that order, nothing else. Every entry
  is stored (method 0), version needed 1.0, made by Unix 2.0, DOS time 00:00:00 on 1980-01-01, mode 0644,
  no flags, extra fields or comments. Storing (instead of deflating) is what makes the archive
  byte-reproducible on any machine: the same files always give the same bytes, whatever the path, the time,
  the Node.js version or its zlib. The reader accepts deflate too (other tools write it).
- **`pack`** reads only the named files (never dotfiles, key files, sources or other archives) and refuses a
  symbolic link in place of any of them. Before writing it applies the app's checks to the files: manifest
  rules (all errors at once), hash declarations, `bundle.sha256` and `icon.sha256` against the files, content
  checks (no nested archive or native binary, PNG or SVG icon), the size limits of `policy/limits.json`, and
  the signature. It then reads the finished archive back with the app's reader and verifier and writes it
  through a temporary file and a rename, so a failure writes nothing and keeps an existing archive. The
  default output is `<id>-<version>.golpo` in the plugin directory; `--out` must end in `.golpo`.
- **Signatures in `pack`**: a `signature` beside the manifest that does not verify (stale after an edit, wrong
  key, malformed) is never packed, with or without `--allow-unsigned`; a manifest that names a `keyId` without a
  `signature` is refused like the app does (a stripped signature). A plugin with no signature at all is packed as
  an unsigned package (the app installs it as unverified) with a warning on stderr; `--allow-unsigned` says that
  is intended and silences the warning. Sign the archive afterwards with `sign <file>.golpo`.
- **`sign <file>.golpo`** reads the archive with the app's reader, adds `keyId` to its manifest when it has none
  (the rewrite `sign` does for a directory), signs the canonical manifest, and replaces the archive atomically,
  the bundle and icon byte for byte. An archive the app would reject is not signed and stays as it was.
  Signing the archive or the directory first gives the same bytes.
- **`verify`** treats the file as hostile: the read is bounded by `maxArchiveBytes`, nothing is extracted,
  every offset and size is checked, inflation stops at the declared size. It runs the app's checks in the app's
  order and prints the app's codes (a manifest can have several; the first failing stage decides the rest).
  Exit 0 only when the app would accept the package and it is signed. An unsigned package is reported as
  unsigned and fails unless `--allow-unsigned` is given; a missing, malformed or non-verifying signature
  (`package.bad-signature`) always fails. For a signed package it prints the key id, not a trust level: the app
  gives first-party trust only to keys of its own keyring. `verify` of a directory is below.
- Agreement is tested in `test/pack.test.ts` against every case of `tools/plugin-fixtures/vectors/package.json`,
  every file of the hostile corpus and the good packages of `golpo_plugin_host/test/fixtures/packages/` (the
  expected codes are read from the indexes the Dart tests use), and `test/fixtures/sdk-packed/` holds archives
  packed here that the Dart installer accepts (`npm run fixtures:sdk-packed` regenerates them; a test fails when
  they are stale).

### The unpacked form (`pack --unpacked`, `verify <directory>`)

Besides the single-file `.golpo`, a plugin can be published as plain files that a GitHub repository or a
web folder serves, and the app installs from there (`UnpackedSource`). `pack --unpacked --out <dir>` writes
that directory:

```sh
golpo-plugin build
golpo-plugin pack --unpacked --sign --key dev.key --out dist/unpacked   # or: GOLPO_PLUGIN_KEY=... without --key
golpo-plugin verify dist/unpacked
```

- **Files**: `manifest.json`, the bundle the manifest names (`plugin.js` by default), the icon when the
  manifest has one, and `signature` when signed, nothing else. They are byte-equal to the entries of the
  `.golpo` that `pack --out` writes (and, signed, of one signed with `sign`), so the two forms verify
  identically. A missing `bundle.sha256` / `icon.sha256` is filled in from the files (the project's own
  manifest is not changed); a declared hash that does not match is `package.hash-mismatch`, never
  overwritten. Publish all files beside each other; the app fetches `manifest.json` first.
- **`--sign`** (both forms) signs as `golpo-plugin sign` does: the key comes from `--key <file>` or the
  `GOLPO_PLUGIN_KEY` environment variable (exactly one of them), a key file readable by others is refused, as
  `sign` does, a key is never accepted as a command-line value and never printed. `keyId` is added to the
  manifest when it has none, an existing `signature` is replaced, and nothing is written when signing fails.
  `--key` without `--sign` and `--sign` with `--allow-unsigned` are usage errors (exit 2).
- **Output directory**: required with `--unpacked`, and it must not exist or must be empty: a non-empty
  directory (even an earlier output) is refused and nothing in it is replaced or deleted. The files are
  written to a temporary sibling directory, checked with `verify`, then renamed into place, so a failed run
  leaves nothing behind.
- **File names**: `bundle.file` must be a flat relative file name ending in `.js` and `icon.file` one ending in
  `.png` or `.svg`: no `/` or `\`, no `..`, no absolute or drive path, nothing starting with a dot, no control,
  bidirectional or non-ASCII characters, no `%`, `?` or `#`, at most `maxPackageFileNameLength` characters,
  and neither may be `manifest.json` or `signature`. The rule is the app's and is enforced where the
  manifest's names are read, so `pack` (both forms) and `verify` refuse a bad name with
  `package.bundle-path-invalid` (`manifest.invalid-field` for the icon).
- **`verify <directory>`** reads only `manifest.json`, the bundle and icon it names and `signature`, bounded
  by the limits and never through a symbolic link (a symlink in place of any of them is
  `package.unsafe-path`; the directory itself may be a link). Other files are never read (the app never
  fetches them) and are listed as ignored. Then it applies the packed form's checks in the same order with
  the same codes: manifest, hash declarations, manifest rules, signature over the canonical manifest (so
  rewriting `manifest.json` with other whitespace or key order still verifies, and changing a field is
  `package.bad-signature`), then the bundle and icon hashes. `--allow-unsigned` and the key id output are as
  for an archive; a removed `signature` of a manifest that names a key is `package.bad-signature`.
- Tested in `test/pack-unpacked.test.ts`, which also runs `verify` over every directory of
  `golpo_plugin_host/test/fixtures/unpacked/` (generated by the Dart side; `unpacked.json` holds the expected
  trust or code) and compares the codes. The API version checks of the app are not part of `verify`.
