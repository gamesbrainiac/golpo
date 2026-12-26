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
| before every push | `make push-report`: changed guardrail files, deleted tests and commit subjects, shown to the owner with the request to push | bootstrap-foundation 7.7 |
| before a push, with the tablet connected | `make e2e-android`: the journeys on the device | bootstrap-foundation 7.21 |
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
