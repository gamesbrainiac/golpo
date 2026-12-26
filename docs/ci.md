# CI

Golpo's full gate, `make check`, runs on the developer's own machine. A small set of checks also runs on GitHub Actions
for every push to `main` (and by hand with "Run workflow"). The workflow is `.github/workflows/ci.yml`.

## What runs on GitHub

Every job runs in the same Debian 12 slim image the development container uses, pinned by digest, with the pinned
toolchain installed by `tools/ci/install-toolchain.sh` (cached by `tools/versions.env` and the checksums file). Project
commands run as the non-root user `golpo`. No secrets are used and the token can only read the repository. The jobs:

| Job | What it runs |
| --- | --- |
| `static` | `make check` with `GOLPO_CHECK_STEPS=format,analyze,trace`: formatting, analysis and traceability, no tests |
| `docs` | the plugin documentation build and every documentation check, and the offline check of the SDK package |
| `sdk` | lint, type check and the snapshot checks of the plugin SDK; its unit tests (without the files described below); the walkthrough and tutorial; the pack check |
| `mock-store` | the mock store as plain Node: health check, its contract tests, and the conformance run of the reference plugin against it |

## What runs only locally, and why

Tests that have to do with BitTorrent, torrent links or debrid providers run locally and never on a hosted CI service.
This is a rule of the project owner, set on 2026-12-26. It means that `make check`, `make bdd`, `make flavour-parity`,
the app and core test suites and the plugin test suites run locally only. The SDK job leaves out, by content, every
unit test file that mentions such a feature. A test that fails only on Linux does not matter; what counts is that the
app works on the Android tablet and on the iPhone. Device tests, the iOS and Android builds and the release pipeline
are not on GitHub either.

## When the local checks run

The lead runs these on the developer's Mac. A target with a task number in the last column does not exist yet.

| When | What | Task |
| --- | --- | --- |
| before every push | the full `make check` | built |
| before every push | `make audit`: licences and known vulnerabilities of every dependency | built |
| before every push | `make build-check`: both apps build, iOS only when an iOS-relevant path changed | bootstrap-foundation 7.4 |
| before every push | `make push-report`: changed guardrail files, deleted tests and commit subjects, shown to the owner, does not hold up the push | bootstrap-foundation 7.7 |
| before a push, with the tablet connected | `make e2e-android`: the journeys on the device | built |
| before a release | `make coverage`, `make fuzz`, `make e2e-ios`, `make record-fixtures` | bootstrap-foundation 5.6, add-plugin-runtime 1.10 and 7.2, add-reference-plugins 6.8 |
| a release | `make release-prepare`; then only the owner signs and publishes | add-open-distribution group 4 |

The owner gives the word for every push to `main`. Nothing runs on a schedule. Still open with the owner: whether iOS
builds or release builds also run on GitHub, and whether pull requests from outsiders get automatic checks; until then
the answer is no.

## The guard

`tools/ci/no-torrent-tests.mjs` reads every workflow under `.github/workflows` and every local action under
`.github/actions`, and fails when one of them could run such a test. It works by an allowlist, not by searching for
words: every project command in a `run` step must be on the list in that file, each entry with its reason.
`tools/test.sh` runs it (and its tests, `tools/ci/test/no-torrent-tests.test.mjs`, with a fixture workflow for each
refusal) inside `make check`. Run it alone with `node tools/ci/no-torrent-tests.mjs`.

What it refuses:

- a command that is not on the list (a message quotes the rule); this includes `make check` without
  `GOLPO_CHECK_STEPS` set to a subset of `format`, `analyze` and `trace`, `make bdd`, `make flavour-parity`,
  `make audit`, `npm test` in `tools` or in a plugin, `dart test`, `flutter test`, and a plugin's `vitest`;
- a reusable workflow, a third-party action, or an action that is not pinned to a full commit;
- another trigger than `push` on `main` and `workflow_dispatch`, a token wider than `contents: read`, secrets,
  podman or docker, an image that is not pinned by digest, a project command that does not run as `golpo`;
- an allowed suite whose files mention torrents, magnet links or debrid providers: the SDK unit tests must be started
  with the `grep -rliE` exclusion list the `sdk` job builds, the mock store's tests and the reference plugin are
  scanned, and so are the SDK scripts, templates and documentation samples that the allowed scripts run;
- an `npm ci` of a package whose install scripts run anything but a build.

## Adding a job

1. Pick commands that are already on the allowlist. A job made only of those needs no change to the guard.
2. If you need a new command, add an entry to `COMMANDS` in `tools/ci/no-torrent-tests.mjs` with the reason it cannot
   run a torrent or debrid test, add the content check that proves it, and add a refusal test and an acceptance test
   to `tools/ci/test/no-torrent-tests.test.mjs`. A suite that runs tests needs a content check of its files.
3. Pin every action to a full commit sha, run project commands with `runuser -u golpo --`, and keep the token read-only.
4. Run `node --test tools/ci/test/no-torrent-tests.test.mjs`. A new workflow is unproven until it has run on GitHub;
   an agent never pushes for that, the owner does.

Related: the `tools/ci/test/toolchain_test.sh` test keeps the install script and the Containerfile in step; goldens are
compared on macOS only (see [`docs/dev-container.md`](dev-container.md)).

## Fuzz tests

`make fuzz [FUZZ_MINUTES=15]` runs every fuzz test of the repository on the developer's Mac, each for `FUZZ_MINUTES`
minutes (default 15) with fresh random seeds. The lead runs it before a release and after a change to a parser or the
sandbox shim. It is not part of `make check` and not on GitHub (the guard above refuses `dart test` in a workflow).
The runner is `tools/fuzz/run.mjs`; it finds the tests by their tag, so nothing is registered anywhere.

For each test it prints the cases run, the duration, the seed range and `PASS` or `FAIL`, and it exits non-zero when
any test failed, printed no result line, ran no case, or did not stop within its budget (plus 120 seconds; it is then
killed with everything it started). Finding no fuzz test at all is also a failure. Its own tests, with stand-in fuzz
tests in place of Dart, run in `make check` (`node --test tools/fuzz/test/run.test.mjs`, also `make test-tools-fuzz`).

Fuzz tests exist for:

| Test | Reads | Task |
| --- | --- | --- |
| `packages/golpo_plugin_host/test/fuzz/package_fuzz_test.dart` | the package archive reader and the manifest reader | add-plugin-runtime 1.10 |
| `packages/golpo_plugin_host/test/fuzz/shim_fuzz_test.dart` | generated JavaScript through the sandbox shim | add-plugin-runtime 2.15 (PLG-215) |
| the EPUB, MOBI and TXT parsers | text files | add-companion-texts (TXT-221) |

(The last two rows do not exist yet; the owners of those tasks add their test as described below and tick their row.)

### Running one

From the package folder, with the tag:

```
cd packages/golpo_plugin_host
fvm dart test test/fuzz/package_fuzz_test.dart --tags fuzz     # 10,000 cases, seeds 1 to 10000
```

When a case fails, the run prints `FUZZ-FAILURE ... seed=<n> (replay: FUZZ_SEED=<n>)` and saves the input under
`build/fuzz/` of the package (`package-<seed>.bin` and a `.txt` with the reason; git ignores `build/`; nothing is
committed for you). Replay exactly that case with `FUZZ_SEED=<n> fvm dart test <file> --tags fuzz`. The same variables
work for every fuzz test that uses `fuzz_support.dart`:

| Variable | Meaning |
| --- | --- |
| `FUZZ_SEED=<n>` | run only the case with seed n |
| `FUZZ_SEED_BASE=<n>` | first seed (default 1); case i uses n + i |
| `FUZZ_CASES=<n>` | number of cases (default 10,000; unlimited when a budget is set) |
| `FUZZ_BUDGET_SECONDS=<n>` | stop starting cases after n seconds (set by `make fuzz`) |
| `FUZZ_OUT=<dir>` | where failing inputs are saved (default `build/fuzz`) |

### Adding a fuzz test

1. Write `<package>/test/fuzz/<thing>_fuzz_test.dart` and start it with `@Tags(['fuzz'])` followed by `library;` (the
   runner finds a test by that annotation in the first 4 KB, in any package).
2. Declare the tag once per package, in its `dart_test.yaml`: `tags:` then `fuzz:`.
3. Keep the test out of the normal run: `tools/test.sh` passes `-x fuzz` to the Dart suites of `golpo_core`,
   `golpo_bdd` and `golpo_plugin_host`. For another package or for the app add `-x fuzz` to its line there. A plain
   `dart test` in a package runs the fuzz tests too (10,000 cases, about a minute): use `-x fuzz`.
4. Build the test on `packages/golpo_plugin_host/test/fuzz/fuzz_support.dart`: `runFuzz(name:, config:
   FuzzConfig.fromEnvironment(), runCase: (seed, rec) async {...})`. A case is built only from its seed (so a replay is
   exact), sets `rec.input` (the bytes to save) as early as it can, sets `rec.kind` and `rec.outcome` (the tables of
   mutation kinds and accepted-versus-refused it prints), and throws on any failed check. The loop adds a 5 second
   limit per case, a bound on resident memory, the `FUZZ-RESULT` line the runner reads, and the saved input. In another
   package copy that one file; do not make a package depend on another package's tests.
5. Give the test its own timeout: `test(..., timeout: Timeout(budget + 10 minutes))`, because the default is 30 seconds.
6. For every case check the property, not only "no crash": the code under test accepts or raises its own documented
   error type, and a second, independent check of what it accepted (limits, names, sizes), so a wrong acceptance is
   found as well. Say with each mutation whether the rules certainly refuse it, or certainly accept it, or leave it open
   (`Cert` in `package_mutators.dart`), and count the accepted share: a fuzzer that is refused at the first byte
   every time tests little.
7. A crash found: add a minimal regression test to the normal suite, with the fix if it is small and clearly right. A
   finding that touches a security limit, a signature or the format is reported, not changed on the spot; pin it with a
   test that asserts today's behaviour (see `test/install/archive_reader_findings_test.dart`).

### What the package fuzz test does

Each case starts from a valid package (the bundled plugins, the good fixtures, small synthetic ones) and applies
one to three mutations: about 50 structural ones on the zip entries (duplicate and case-different names, wrong sizes,
CRCs and methods, local and central headers that disagree, absolute, `..`, backslash, control, bidirectional and
over-long names, invalid UTF-8 names, flags, zip64 and AES fields, comments, symbolic links, overlapping and hidden
entries, more than 16 entries, high compression ratios up to and past the 5 MB limit, bombs whose header lies, corrupt
deflate data, archive and native-binary magic, icon and signature limits, prefixes, suffixes and archive comments);
34 on the manifest text (strict UTF-8 and BOM, duplicate keys at any depth, also spelled with escapes, deep and
huge JSON around the 32-level and 256 KB limits, wrong types, extreme and malformed numbers, lone surrogates, comments,
trailing commas and garbage, odd whitespace); and about 19 byte-level ones on the finished archive (bit and byte flips,
truncation, inserted, deleted, duplicated and spliced ranges, patched header fields). A third of the cases feed the
manifest reader directly with full validation. Nothing may be written outside the staging base, and a refused read
leaves no staging directory.
