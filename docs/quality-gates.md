<!-- docs-check -->
# Quality gates

This page lists every check that guards the code of Golpo, how to run it, and when it runs. It does not repeat the
details: each check has its own guide, linked below. If this page and the code disagree, the code is right.

Golpo has no pull requests for its own work. Agents work on a branch in their own worktree. The lead merges the branch
into `main` on the developer's Mac, and the owner says yes or no to every push of `main`. The checks below are how the
lead and the owner know a push is safe.

## What runs when

| When | Check | Command |
| --- | --- | --- |
| on every commit | the secret scan of the staged content | runs by itself (the one commit hook) |
| before a task is done | the one final gate of the task | `make check`, or `make check-docs` for documents only |
| before every push of `main` | the full gate on the merged tree | `make check` |
| before every push of `main` | secrets and keystores in the commits to push | `make secret-scan` |
| before every push of `main` | licences and known advisories of every dependency | `make audit` |
| before every push of `main` | the Android and iPhone builds, only where a changed path reaches them | `make build-check` |
| before every push of `main` | the list for the owner: changed guardrail files, removed tests, commit subjects | `make push-report` |
| before every push of `main` | the text about what is new for the releases page | `make whats-new-check` |
| before a push, tablet connected | the journeys on the device | `make e2e-android` |
| before a release | line coverage against the thresholds and the baseline | `make coverage` |
| before a release | the journeys on an iOS simulator | `make e2e-ios` |
| on GitHub, for a push to `main` | formatting, analysis, traceability, documentation checks, plugin SDK, mock store | the workflow `.github/workflows/ci.yml` |
| on GitHub, for a push to `main` | a test APK of Golpo Open is built and the file is checked; no test runs | the job `apk` of the same workflow (`make build-android-open-test`) |
| on GitHub, for a push to `main`, when all of that passed | the test APK is added to the releases page as a pre-release | the job `prerelease` ([ci.md](ci.md#the-releases-page)) |

"Before every push" is the lead's job, on the lead's machine. Nothing runs on a schedule, and nothing runs by itself on
a pull request from an outsider: see [ci.md](ci.md#pull-requests-from-outsiders).

## The gates, one by one

### The commit hook: secret scan

`make setup` installs one git hook with lefthook (`lefthook.yml`). It runs `tools/hooks/secret-scan.sh` on the staged
content with the rules of `.gitleaks.toml`, and looks for keystore files too. A finding names the rule, the file and the
line, never the secret, and the commit is refused. There is no hook for formatting, analysis, commit messages or
pushing: a slow hook gets skipped and then protects nothing. A hook can still be skipped with `git commit --no-verify`,
so `make secret-scan` checks the commits again before a push. That includes commits made by a cherry-pick or a merge.

```sh no-check
make secret-scan                 # origin/main..HEAD
make secret-scan BASE=main       # another base
make secret-scan ALL=1           # the whole history
```

### `make check`: the full gate

It runs five steps and prints one `PASS` or `FAIL` line for each: `format`, `analyze`, `test`, `bdd` and `trace`. It
runs all of them even when one fails, and exits 1 if any failed. A run waits for one of two free slots on the machine
and says so once a minute; that wait is normal. A run takes 17 to 20 minutes once it has started.

```sh no-check
make check
GOLPO_CHECK_STEPS=format,analyze,trace make check    # a subset, no tests; this is what GitHub runs
```

What the steps cover is in [AGENTS.md](../AGENTS.md) (the loop and the commands) and [bdd.md](bdd.md) (`bdd` and `trace`).
`analyze` and `test` also run the guard scripts under `tools/guardrails/`, for example the rule that Golpo uses podman
and never docker.

`make trace` is the quick way to see that every scenario of the specification has a feature scenario with the same
name. A scenario that is not built yet carries `@wip` and its task id, and the trace check lists it as deferred.

```sh
make trace
```

### `make check-docs`: the short gate

For a change that touches only `README.md` and Markdown under `docs/`. It compares with local `main`, so merge `main`
first. It refuses any other change with exit 2 and lists the files; then the full gate is needed. Never move or hide a
file to make it accept the change. To run the shell blocks of one document that carries `<!-- docs-check -->`:

```sh no-check
make check-docs
make docs-check ARGS=docs/quality-gates.md
```

### `make audit`: licences and advisories

Two audits, always both. The licence audit works offline and checks every dependency against
`tools/audit/allowed-licences.txt`; a licence that is not on the list fails and names the package and the licence. The
vulnerability audit asks the network (npm, and osv.dev for Dart and Gradle) and fails on a high or critical advisory,
also for a dependency that is already in use, and names the dependency and the advisory. It sends package names and
versions only. If a service cannot be asked it says `NOT RUN` and exits 3: that is never a clean
result. `make audit` is not part of `make check`. Details: [tools/audit/README.md](../tools/audit/README.md).

### `make build-check`: builds before a push

Builds the store and the open Android debug APKs and the unsigned iOS simulator apps, but only what a changed path can
reach, runs `make guard-flavours` and `make flavour-parity`, and prints `PASS`, `FAIL`, `SKIP` or `NOT CHECKED` for each. Without Xcode the iPhone build is never passed silently. Details:
[ci.md](ci.md#the-build-check).

```sh no-check
make build-check                 # compare with origin/main
make build-check SKIP_IOS=1      # no Xcode here, said on purpose
```

### `make coverage`: before a release

Runs the Dart and Flutter suites with coverage (about 25 minutes) and fails when a package is below its number in
`tools/coverage/thresholds.json` or more than one percentage point below `tools/coverage/baseline.json`. It runs on the
developer's machine only, because the suites hold torrent and debrid tests. `make coverage-baseline` rewrites the
baseline; the lead commits it with a release. Details: [ci.md](ci.md#coverage).

### `make push-report`: the list for the owner

Reads git only and changes nothing. It lists the changed guardrail files (the paths in `CODEOWNERS`), marks the ones
that were weakened, lists tests that were removed or skipped (`tools/guardrails/test-removal.mjs`), and lists commit
subjects that are not Conventional Commits. The list is shown to the owner with the push and does not wait for an
answer. Details: [ci.md](ci.md#the-push-report).

```sh no-check
make push-report                 # origin/main..HEAD
make push-report BASE=main
```

### Device tests

`make e2e-android` and `make e2e-ios` run the journeys on a real tablet or a simulator. Never run `flutter test
integration_test/...`, `flutter drive`, `flutter run` or `flutter install` by hand while the owner's tablet is plugged
in: the Flutter tool picks it as the target. See [device-tests.md](device-tests.md).

### What runs on GitHub

A small set, for a push to `main` and by hand: formatting, analysis and traceability, the documentation checks, the
plugin SDK without the files that mention torrents or debrid, the mock store, and one build: a test APK of Golpo Open,
which is not a release and which GitHub then adds to the releases page as a pre-release ([ci.md](ci.md#the-test-apk)). No test suite of the app runs there,
and no torrent or debrid test ever runs on a hosted service. The rule and the guard that keeps it
(`tools/ci/no-torrent-tests.mjs`) are in [ci.md](ci.md#what-runs-only-locally-and-why). Release builds and signing are
on the owner's Mac: see [releasing.md](releasing.md).

## The rules for a push to `main`

1. **Green local gate.** The lead merges the agent branches into `main` and runs the full `make check` on the merged
   tree (a documentation-only change needs `make check-docs`). A known load flake (a test that passes when run alone) is
   reported, not hidden. A failing test is fixed, never skipped, weakened or tagged `@wip` to get green.
2. **The other checks.** `make secret-scan`, `make audit` and `make build-check` for the commits to push. The lead writes a new
   section in [whats-new.md](whats-new.md) and runs `make whats-new-check` ([ci.md](ci.md#whats-new)).
3. **The push report.** `make push-report` is shown to the owner with the report of the push.
4. **The owner's word.** The owner says yes to every push of `main`. Nobody else pushes it, and an agent never pushes.

## Guardrail files

A guardrail file decides whether a change is allowed in: hooks, the workflow, the gate scripts, analysis options,
coverage thresholds, the trace check, the licence list, the plugin network allowlists, the signing files. `CODEOWNERS` is
the one list of them. It enforces nothing, and the repository has no branch protection. The protection is that
`make push-report` shows every changed guardrail file to the owner, with a `WEAKENED` mark where that can be told.

How to ask for a change to a guardrail file:

1. **Say it in the task.** A change to a guardrail file is made only when the task names it. A task tagged security, and
   any change to a guardrail file, is reviewed by a reviewer agent on the opus tier or by a human before it is done
   (see [AGENTS.md](../AGENTS.md)).
2. **Never loosen a check to get green.** Do not lower a threshold, remove a lint rule, add a licence or an `.allow`
   line, or remove a capability from `tools/trace/in-progress.txt` to make a gate pass. If a gate is wrong, fix the
   code, or ask for the change as below.
3. **Ask in the report.** An agent that thinks a guardrail should change says so in its report: which file, what change,
   and why. The lead writes it up for the owner as a new task. The owner decides.
4. **The change shows up again at the push.** `make push-report` lists the file with the others, so the owner sees it a
   second time before it reaches `main`.

New guardrail files go into `CODEOWNERS` in the same commit. A guard test (`tools/push-report/test/codeowners.test.mjs`)
fails when a path in it matches no tracked file.

## Related

- [AGENTS.md](../AGENTS.md): the loop, scope rules and the one final gate for agents
- [ci.md](ci.md): GitHub, the build check, coverage, the push report and the torrent guard
- [bdd.md](bdd.md): scenarios, `make bdd` and `make trace`
- [device-tests.md](device-tests.md): the journeys on a device
- [releasing.md](releasing.md): what happens for a release
