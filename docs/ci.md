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
| before every push | `make build-check`: the Android and iPhone apps are built and checked, each only when a changed path can reach it | built |
| before every push | `make push-report`: changed guardrail files, deleted tests and commit subjects, shown to the owner, does not hold up the push | built |
| before a push, with the tablet connected | `make e2e-android`: the journeys on the device | built |
| before a release | `make coverage`: line coverage of the Dart and Flutter packages against `tools/coverage/thresholds.json` and the baseline | built |
| before a release | `make fuzz`, `make e2e-ios`, `make record-fixtures` | add-plugin-runtime 1.10 and 7.2, add-reference-plugins 6.8 |
| a release | `make release-prepare`; then only the owner signs and publishes | add-open-distribution group 4 |

The owner gives the word for every push to `main`. Nothing runs on a schedule. Still open with the owner: whether iOS
builds or release builds also run on GitHub, and whether pull requests from outsiders get automatic checks; until then
the answer is no.

## The build check

`make build-check` is run on the developer's Mac before a push, because the iPhone build needs Xcode and the owner
decided on 2026-12-26 that builds are not run on GitHub. It compares the work (commits, uncommitted and untracked
files) with a base, builds only what the changed paths can reach, and prints one line per build.

```sh no-check
make build-check                 # compare with origin/main
make build-check BASE=main       # compare with another ref
make build-check ALL=1           # build everything, whatever changed
make build-check SKIP_IOS=1      # no Xcode here: say so on purpose
```

Which builds: the store and the open Android debug APKs (`make build-android-store`, `make build-android-open`) when
anything that can reach the Android app changed, and the unsigned iOS simulator app of the store edition
(`make build-ios-store`) when anything that can reach the iPhone app changed. That is the app, the packages, the assets,
the pubspec files, the pinned versions, the Makefile and the build scripts; `app/android` and `tools/android` only
the Android app, `app/ios` and `tools/ios` only the iPhone app. Documentation, plan text, feature files, tests, plugin
sources (a plugin reaches the app as the committed bundle in `app/assets/plugins`, which is an app path) and tooling that
only checks or documents need no build, and the check says so ("not needed, because only documentation, plan text and
tooling changed"). The rules are in `tools/build-check/classify.mjs` and list what is safe to skip: a path that no rule
knows builds both apps and is named in a warning, and a test fails for a new top-level folder, or a new entry of `app/`
or `tools/`, that nobody classified.

What is checked in what was built:

| Check | Android (each flavour) | iPhone |
| --- | --- | --- |
| application or bundle id and label | the flavour's (`me.nafiulis.golpo` "Golpo", `me.nafiulis.golpo.open` "Golpo Open") | the store's |
| no test copy | not `.e2e`, not "Golpo test" | not `.e2e` |
| bundled plugins | every file of `app/assets/plugins` is inside, byte for byte, and nothing else | the same |
| development trust | no development certificate (`res/raw/golpo_dev_ca.pem` is empty, the development CA's bytes and name are absent) | no development CA, no App Transport Security relaxation |
| icon | a launcher icon, none of the Flutter template's | `AppIcon*.png` and `Assets.car`, none of the template's |
| minimum version | | `MinimumOSVersion` is the pin `IOS_MIN_VERSION` |
| downloads extension | | `PlugIns/*.appex` may be absent; when present its bundle id is inside the app's and its minimum version is the pin |

These are debug builds, which hold the development-hosts code path by design; `make guard-dev-trust` checks the release
builds for that.

The result lines are `PASS` (with the time, the size and the difference against the last recorded build, kept in
`build/build-check/last.json`), `FAIL` (with the reason, and the end of the build log, kept in
`build/build-check/logs/`), `SKIP` ("not needed, because ...") and `NOT CHECKED`. The command exits 1 on any `FAIL`.
Without Xcode the iPhone build is never passed silently: the line says the build could NOT be checked and the command
exits 1, unless `SKIP_IOS=1` was given, which prints `NOT CHECKED` and the final line says so. It builds only: it never installs or runs anything, so it is safe with the tablet plugged in. The tests
(`tools/build-check/test`, run by `make check` and alone by `make test-tools-build-check`) use a pretend `make`, `aapt2`
and `xcodebuild` in fixture repositories; a real build never runs inside `make check`.

Open edition on iOS: not built yet (add-open-distribution 1.12 extends this command to both editions and runs
`make flavour-parity`).

## Coverage

`make coverage` runs the Dart and Flutter suites with coverage, one after the other (`golpo_core`, `golpo_plugin_host`,
`golpo_bdd`, `app`), merges the line coverage into `build/coverage/lcov.info` (git-ignored) and prints one table: package,
lines covered, percent, threshold, baseline, difference. It exits 1 when a package is below its threshold in
`tools/coverage/thresholds.json` (a flat map from package to percent: the lowest coverage it may have), or when a package or
the total is more than 1 percentage point below the baseline (exactly 1 point passes); it exits 2 when it cannot measure: a
suite fails, a package has no lcov file or no lines, or an lcov file is broken. A figure is never 0 % or skipped. A file counts
only for the package whose folder holds it (`dart test` also reports path dependencies). A full run takes about 25 minutes.

It is a developer-machine command: the suites hold torrent and debrid tests, so it refuses to run when `CI` or
`GITHUB_ACTIONS` is set, and it is in no workflow and not in `make check` (only its fixture tests are: `make test-tools-coverage`).

```
make coverage                         # against tools/coverage/baseline.json
make coverage BASELINE=<file>         # against another baseline file
make coverage-baseline                # rewrite tools/coverage/baseline.json from a fresh run; the lead commits it with a release
```

What is configured, and why, is in one place, `tools/coverage/config.json`: the measured packages, the files that do not
count (`exclude`: generated code such as `*.g.dart` from drift, the public suffix list and the QuickJS bindings, mocks,
`dist` folders and plugin bundles) and what is not measured (`notMeasured`: the TypeScript packages, because vitest needs
its coverage package, a development dependency not yet approved; `golpo_engine_hook`, which has no tests). Lowering a number
in `thresholds.json` is listed as weakened by `make push-report`.

## The push report

`make push-report` is run before a push and its text goes to the owner with the report of the push. It reads git only:
no fetch, no network, no push. It covers the commits between a base and the commit to be pushed, and the files changed
since their merge base.

```sh no-check
make push-report                      # origin/main..HEAD
make push-report BASE=main            # another base
make push-report HEAD=<commit>        # the exact commit the lead pushes, when it is not the checked-out one
```

The first line says how many commits and whether there is anything to look at. Then, only when there is something:

- **Guardrail files that changed**: the files named in `CODEOWNERS` (hooks, `.github/`, `tools/ci/`, `tools/guardrails/`
  with the development-trust guard, analysis options, coverage thresholds, the trace check and its list, the licence list,
  `tools/check.sh`, `tools/build-check/`, the plugin network allowlists), each with a few words on what it protects and
  how many lines changed. A file marked `WEAKENED` carries the reason underneath. It is marked only where that can be told
  reliably: a threshold number that went down or was removed; a lint rule removed or turned off, an analyzer error lowered
  or set to `ignore`, a new `exclude` or a strict flag turned off in an analysis options file; a new entry in
  `tools/audit/allowed-licences.txt`; a new line in a `*.allow` file; a capability removed from
  `tools/trace/in-progress.txt`. Any other edit (the trace check's code, `tools/ci`, scripts, the allowlists in code) is only listed with its size:
  the report never guesses. A deleted guardrail file is marked `REMOVED`.
- **Tests removed or skipped**: the findings of `tools/guardrails/test-removal.mjs`, unchanged.
- **Commit subjects that are not Conventional Commits**, with an example of a valid one. The types are `feat`, `fix`,
  `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore` and `revert`, then an optional `(scope)`, an
  optional `!`, a colon and a space; merge commits and `Revert "..."` are not judged. Every non-merge subject on `main` today passes.

Owner decision of 2026-12-26: the list is SHOWN and does not hold the push up. Guardrail files and removed tests leave
the exit code at 0; only a subject that is not conventional, or a report that could not be made (a base or commit that
git does not know, no `CODEOWNERS`), exits 1. When the base is ahead of the commit, the report says so.

`CODEOWNERS` in the repository root is the single list of guardrail paths. It enforces nothing: GitHub reads it, but
the repository does not require a code owner's review. A guard test (`tools/push-report/test/codeowners.test.mjs`, run
by `make check`) fails when a path in it matches no tracked file; a file that is not built yet is named with `[not yet]`
at the start of its comment. To change the list, edit `CODEOWNERS` (the change is itself reported). The tests are
`make test-tools-push-report`.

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
