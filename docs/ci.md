# CI

Golpo's full gate, `make check`, runs on the developer's own machine. A small set of checks also runs on GitHub Actions
for every push to `main` (and by hand with "Run workflow"). The workflow is `.github/workflows/ci.yml`.

All the checks, when each runs and the rules for a push to `main` are on one page: [quality-gates.md](quality-gates.md).

## What runs on GitHub

Every job runs in the same Debian 12 slim image the development container uses, pinned by digest, with the pinned
toolchain installed by `tools/ci/install-toolchain.sh` (cached by `tools/versions.env` and the checksums file). Project
commands run as the non-root user `golpo`. No secrets are used and the token can only read the repository. The last job,
`prerelease`, is the exception to all of this: see [The releases page](#the-releases-page). The jobs:

| Job | What it runs |
| --- | --- |
| `static` | `make check` with `GOLPO_CHECK_STEPS=format,analyze,trace`: formatting, analysis and traceability, no tests. The job summary shows the PASS and FAIL lines and, when there are any, the analyzer findings and the files the formatter would change (at most 100 lines, as plain text in a code fence, never run or interpreted) |
| `docs` | the plugin documentation build and every documentation check, and the offline check of the SDK package |
| `sdk` | lint, type check and the snapshot checks of the plugin SDK; its unit tests (without the files described below); the walkthrough and tutorial; the pack check |
| `mock-store` | the mock store as plain Node: health check, its contract tests, and the conformance run of the reference plugin against it |
| `apk` | `make build-android-open-test`: builds a test APK of Golpo Open, checks the finished file and offers it for download. No test runs. See [The test APK](#the-test-apk) |
| `prerelease` | only for a push to `main`, after all the others have passed: puts that APK on the releases page as a pre-release. It runs no code of the repository. See [The releases page](#the-releases-page) |

## What runs only locally, and why

Tests that have to do with BitTorrent, torrent links or debrid providers run locally and never on a hosted CI service.
This is a rule of the project owner, set on 2026-12-26. It means that `make check`, `make bdd`, `make flavour-parity`,
the app and core test suites and the plugin test suites run locally only. The SDK job leaves out, by content, every
unit test file that mentions such a feature. A test that fails only on Linux does not matter; what counts is that the
app works on the Android tablet and on the iPhone. Device tests, iPhone builds, release builds, signing and publishing
are not on GitHub either. The one build there is the test APK below.

## The test APK

The job `apk` builds Golpo Open for Android on every push to `main`, and by hand with "Run workflow". The owner asked for
it on 2026-12-29. That changes the decision of 2026-12-26 that no build runs on GitHub, for this one build only.

**It is a test build, not a release.**

- **What it is.** The same optimised build (Flutter's profile mode) that the lead installs on the owner's tablet. It is
  signed with a debug key, uses no secret and no key of the owner, and the app never offers it as an update.
- **One build cannot be installed over another.** Every run makes a debug key of its own, and Android refuses an update
  that is signed with another key. Remove the installed Golpo Open first. That deletes its library and settings, so make
  a backup in the app before.
- **Its data can be read over USB.** A profile build stays open to debugging tools, so a computer that the phone trusts
  for USB debugging can read what the app has stored.
- **Where it is.** After a push to `main`, on the [releases page](#the-releases-page), for anyone and without a login. Also
  on the page of the run, under "Artifacts": `golpo-open-test-<commit>`, a zip with one APK. Anyone who
  is logged in to GitHub can download it, for 14 days. The summary of the run gives the size and the SHA-256.
- **What is checked before it is offered.** The application id and the name are those of Golpo Open, the bundled plugins
  are the committed ones, the icon is the edition's, it is not the test copy of the device tests, and it holds no
  development code, certificate or network setting. When a check fails there is no download.
- **What is not checked.** Nobody has started the app, and no test ran in the job. `make check` on the developer's Mac
  is still the gate.

The same command works on a Mac and puts the file into `build/test-apk/`, signed with that Mac's debug key. It installs
nothing. A file that was downloaded is checked again before it is installed, from a checkout of the same commit:

```sh no-check
make build-android-open-test
node tools/build-check/test-apk.mjs <file.apk> open
```

### The releases page

The job `prerelease` adds the test APK of every push to `main` to the repository's releases page (owner decision of
2026-12-29, for test builds only: real releases, signing and publishing stay with the owner). It makes one pre-release
for the commit that was pushed: tag `test-<8 characters of the commit>`, title "Golpo Open test build <8 characters>",
file `Golpo-Open-test-<8 characters>.apk`, and a description with [what's new](#whats-new) first, then what a test build is, the
commit and the SHA-256. It is never marked as the latest release. The app looks for updates in another repository, asks there for the
latest release only, and refuses a tag of this form, so it never offers a test build.

**When it runs.** Only for a push to `main` of this repository, and only when every other job has passed. "Run workflow",
another branch and a fork make no pre-release. When several pushes wait for their turn, GitHub drops all but the newest,
and a dropped run makes none.

**What it may do.** It is the only job whose token may write (`contents: write`; `actions: read` lets it fetch the
artifact). So it does not check out the repository, uses no action, and starts only `gh`, `unzip` and `sha256sum` of
GitHub's own runner, which are not pinned. It takes the artifact by the number that the job `apk` hands over, checks that
it belongs to this run, and compares its SHA-256 with the one that `apk` measured.

**What it never does.** It does not change or delete a release or tag that was there before:

| What is there | What happens |
| --- | --- |
| the pre-release of this commit | nothing changes and the job passes, also when the run built the APK again and the new file differs |
| a release with this tag that is something else, or the tag on another commit | nothing changes and the job fails |
| a draft of a run that was cut off | it stays, only the owner sees it and may delete it; the job makes a new one and publishes that |
| GitHub does not answer | the job fails; it never takes that for "there is none" |

`gh release create` with a file makes a draft, uploads the file, and publishes the draft last; if a step fails, it removes
the draft that it has just made. So a release without its APK is never public, and "Re-run failed jobs" on the page of the
run is always safe. It works for 14 days, as long as the artifact exists. GitHub can refuse the tag when `main` has moved on
in the meantime and the commit changed a file under `.github/workflows`: then that commit gets no pre-release.

**Why the script stands in the workflow, and twice.** The job must not check out the repository, so it cannot start a script
of it. The script is therefore inside `ci.yml`, and the same text is in `tools/ci/prerelease-job.yml`. The guard compares
the two byte for byte instead of judging the commands one by one, and so does the secrets policy
(`tools/release/secrets-policy.mjs`), because the job uses the token that GitHub makes for the run. The job must be the end of
`ci.yml`, must wait for every other job, and no unusual variable may be set for the whole workflow. To change it, change both
files; `make push-report` then shows the owner both. `tools/ci/test/prerelease-job.test.mjs` runs the script from `ci.yml`
against a fake `gh`.

### What's new

Owner decision of 2026-12-29: every test build says in plain words what is new for the people who use the app. The lead
writes it in [whats-new.md](whats-new.md) before each push, as a new section at the top. It is not the
[change list of a finished release](releasing.md#the-change-list-of-a-release-task-43-drafted-by-a-command-approved-by-the-owner):
that one starts as a draft from the commit messages, covers everything since the last release, and is approved by the
owner. The sections here are good material for rewriting it, and no command copies them.

```sh no-check
make whats-new-check                 # the committed text against origin/main: checks it and shows what the page will say
make whats-new-check BASE=<commit>   # against another commit
```

It exits 1 for a text that is not allowed. It only warns when files that reach the Android app changed and there is no new
section. It is not part of `make check`; there, a test only checks that the newest section may be published.

**Which sections are shown.** Those that the last test build on the releases page did not have, at most 5. That build is the
nearest earlier commit with a tag `test-<8 characters>`, not the commit before the push, because the run of an earlier push
may have failed. Without a new section the page says
"No notes were written for this build." and does not repeat old news. "Nothing that you would notice in the app." stands there
only when the lead wrote it.

**What is allowed.** Sentences, simple lists, bold, `code`, and links to this repository or to `nafiulis.me/golpo`; at most
1500 characters in a section. HTML, pictures, other links, `@`, blocks of code, invisible characters and internal numbers
such as tickets are refused. Then the job `apk` fails before it builds, and says why.

**How the text stays text.** The job `apk` can only read the repository. It checks the text before the build starts, so that nothing
the build downloads can change it, and hands it on as one job output with a random end mark, so that no line of the text can
add another output. The job `prerelease` gets it in an environment variable, never inside the script. It refuses
HTML, `@`, pictures, other links and a text that is too long once more, in case the output of `apk` was forged, writes it into a file with `printf '%s'`, and gives `gh` that file. The shell does not
read the text as a command at any point.

### How it is built

The job `apk` installs the JDK from Debian, and the Android SDK, NDK and CMake and the Rust compiler of the speech recogniser
(`tools/container/install-rust.sh`, into `/opt/golpo-rust`, loaded anew in each run) with `tools/ci/install-android.sh`: pinned in
`tools/versions.env`, each download checked against the SHA-256 in `tools/container/checksums.txt`, and cached. The build
cannot change that folder and no licence is accepted in it, so Gradle cannot fetch a part that is not pinned. When a
Flutter or plugin update needs another part, the job fails and names it: add the version and its checksum row. Gradle
itself and the libraries come from their usual servers during the build, as they do on the Mac.

## When the local checks run

The lead runs these on the developer's Mac. A target with a task number in the last column does not exist yet.

| When | What | Task |
| --- | --- | --- |
| before every push | the full `make check` | built |
| before every push and before a release | `make audit`: licences and known vulnerabilities of every dependency; the lead runs it and reports a finding to the owner (no scheduled job, no issue creation) | built |
| before every push | `make build-check`: the Android and iPhone apps are built and checked, each only when a changed path can reach it | built |
| before every push | `make push-report`: changed guardrail files, deleted tests and commit subjects, shown to the owner, does not hold up the push | built |
| before every push | `make whats-new-check`: the text for the releases page ([What's new](#whats-new)); warns when the app changed and the text did not | built |
| before every push | `make secret-scan`: secrets and keystores in the commits to be pushed, also those a skipped hook, a cherry-pick or a merge let through; it exits 1 on a finding, and then nothing is pushed | built |
| before a push, with the tablet connected | `make e2e-android`: the journeys on the device | built |
| before a release | `make coverage`: line coverage of the Dart and Flutter packages against `tools/coverage/thresholds.json` and the baseline | built |
| before a release | `make e2e-ios`: the same journeys on an iOS simulator that the command makes and deletes ([device-tests.md](device-tests.md#on-an-ios-simulator)) | built |
| before a release | `make fuzz` | add-plugin-runtime 1.10 |
| before a release | `make record-fixtures`: re-records the LibriVox and Open Library fixtures from the real services into `build/record-fixtures` and prints what differs; never gutenberg, never the debrid services ([plugin fixtures](../plugins/org.golpo.librivox/fixtures/README.md#re-recording)) | built |
| a release | `make release-prepare`; then only the owner signs and publishes | add-open-distribution group 4 |

The owner gives the word for every push to `main`. Nothing runs on a schedule. Owner decisions of 2026-12-26: pull
requests from outsiders get no automatic check (see "Pull requests from outsiders" below), and iOS builds and release
builds run only on the owner's Mac.

## Pull requests from outsiders

Owner decision of 2026-12-26: a pull request from someone outside the project gets no automatic check. The workflow
`ci.yml` runs only on a push to `main` and by hand, so it never starts for a pull request in any case; the repository
setting below is a second lock, in case a workflow with a pull request trigger is added by mistake.

How an outside pull request is handled, in this order:

1. **Read it first.** The owner reads the whole diff on GitHub before anything of it runs on a machine: new or changed
   scripts, `Makefile`, hooks, workflows, `package.json` and its lock file (install scripts), the `CODEOWNERS` paths and
   the guardrail files `make push-report` lists. Nothing is fetched or built before that reading is done.
2. **Then the full gate, locally.** The owner (or the lead) fetches the branch into a separate worktree on the developer's
   Mac and runs the full `make check` there, plus `make push-report BASE=main` for the guardrail and removed-test list.
   The GitHub jobs are not asked for and are not a substitute: they hold the small set above only.
3. **Then a squash merge.** The pull request is merged on GitHub with "Squash and merge" (the only method the repository
   offers) with a Conventional Commits subject, and the merged branch is deleted. After that `main` is checked as for any
   other push.

## Repository settings

`tools/ci/repo-settings.sh` holds the three settings that this flow needs. It changes a setting only for the owner, who
runs it by hand; an agent runs only `--dry-run`, and its tests use a fake `gh` (`tools/ci/test/repo-settings.test.mjs`,
run by `make check`).

```sh no-check
bash tools/ci/repo-settings.sh --dry-run                       # prints the calls; makes no call, changes nothing (also the default)
bash tools/ci/repo-settings.sh --apply                         # the owner: shows the target, asks, applies, reads back
bash tools/ci/repo-settings.sh --apply --repo OWNER/NAME       # for another repository than the git remote `origin`
```

`--apply` first reads the repository (GET only) and prints the name `gh` reaches and the settings now, then waits for the
owner to type that `OWNER/NAME`; anything else ends with exit code 2 and no change. It then makes two calls, reads both
settings back, and exits 1 when what GitHub reports is not what was set. It needs `gh` logged in as someone with admin
rights on the repository.

| Setting | Call | What it does | What it does not do |
| --- | --- | --- | --- |
| Squash merging only | `gh api -X PATCH repos/OWNER/NAME -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false` | The merge button of a pull request offers only "Squash and merge" | It does not stop a push to `main`: the lead pushes `main` directly, and there is no branch protection or ruleset. It does not change the title or message of the squash commit |
| Merged branches are deleted | `... -F delete_branch_on_merge=true` (same call) | The branch of a pull request is deleted when it is merged | It does not delete a branch that was merged outside GitHub, and not an old branch |
| Outside contributors need approval | `gh api -X PUT repos/OWNER/NAME/actions/permissions/fork-pr-contributor-approval -f approval_policy=all_external_contributors` | A workflow run started by a pull request of anyone who is not a collaborator waits until a person with write access approves it | It runs nothing and approves nothing; the repository has no pull request workflow today. It does not limit what an approved run may do, and it does not cover the workflows' own token or secrets (there are no secrets, and the token is read-only except in the job `prerelease`, which never runs for a pull request) |

The default permission of the workflow token (Settings, Actions, General, "Workflow permissions") can stay at read-only: the job
`prerelease` asks for its own, and `ci.yml` gives every other job `contents: read` whatever the default is.

Settings that need no call are not set: no branch protection, no required review and no required status check, because
`main` is pushed by the lead after the local gate and the owner's word. If GitHub rejects the third call (the policy
needs a repository where Actions is enabled, and an organisation may manage it for its repositories), the owner sets
the same thing by hand under Settings, Actions, General, "Fork pull request workflows from outside collaborators",
"Require approval for all outside collaborators".

The calls were checked against GitHub's REST documentation on 2026-12-26: "Update a repository"
(`docs.github.com/en/rest/repos/repos`) and "Fork PR contributor approval"
(`docs.github.com/en/rest/actions/permissions`), whose allowed values are `first_time_contributors_new_to_github`,
`first_time_contributors` and `all_external_contributors`.

## The build check

`make build-check` is run on the developer's Mac before a push, because the iPhone build needs Xcode and the owner
decided on 2026-12-26 that builds are checked here and not on GitHub (the test APK above does not replace this check). It compares the work (commits, uncommitted and untracked
files) with a base, builds only what the changed paths can reach, and prints one line per build.

```sh no-check
make build-check                 # compare with origin/main
make build-check BASE=main       # compare with another ref
make build-check ALL=1           # build everything, whatever changed
make build-check SKIP_IOS=1      # no Xcode here: say so on purpose
```

Which builds: the store and the open Android debug APKs (`make build-android-store`, `make build-android-open`) when
anything that can reach the Android app changed, and the unsigned iOS simulator apps of both editions
(`make build-ios-store`, `make build-ios-open`) when anything that can reach the iPhone app changed. Each edition and platform
has its own result line, so a break that only the open edition has fails the check and names it ("FAIL  android open").
Two more lines follow: `guard flavours` runs `make guard-flavours` (it builds its own release APKs, because the guard judges
release builds only and the debug APKs above cannot be given to it) when the Android app can be reached, and `flavour parity`
runs `make flavour-parity` when either app can be reached. A failure in any line fails the check, and a failing line does not
hide the others. There is no hosted build matrix: all of this runs on the developer's machine. That is the app, the packages, the assets,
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
| application or bundle id and label | the flavour's (`me.nafiulis.golpo` "Golpo", `me.nafiulis.golpo.open` "Golpo Open") | the flavour's, the same two |
| no test copy | not `.e2e`, not "Golpo test" | not `.e2e` |
| bundled plugins | every file of `app/assets/plugins` is inside, byte for byte, and nothing else; the store flavour has the list of `app/store_plugins` and no plugin of the open edition only | the same |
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
  `tools/check.sh`, `tools/build-check/`, the plugin network allowlists, the signing files of `tools/release/`), each with a few words on what it protects and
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
- another trigger than `push` on `main` and `workflow_dispatch`, a token wider than `contents: read` in any place but the job
  `prerelease`, that job with any change ([why](#the-releases-page)), secrets, podman or docker, an image that is not pinned by digest, a project command that does not run as `golpo`;
- an allowed suite whose files mention torrents, magnet links or debrid providers: the SDK unit tests must be started
  with the `grep -rliE` exclusion list the `sdk` job builds, the mock store's tests and the reference plugin are
  scanned, and so are the SDK scripts, templates and documentation samples that the allowed scripts run;
- an `npm ci` of a package whose install scripts run anything but a build;
- every build target but `make build-android-open-test`, and that one too when its recipe changed, when it got a
  prerequisite, or when a shell script behind it names a test command or a script the guard does not read, or starts
  Flutter with anything but `build apk`. The guard does not read the Gradle files or the build hooks of packages.

## Adding a job

1. Pick commands that are already on the allowlist. A job made only of those needs no change to the guard.
2. If you need a new command, add an entry to `COMMANDS` in `tools/ci/no-torrent-tests.mjs` with the reason it cannot
   run a torrent or debrid test, add the content check that proves it, and add a refusal test and an acceptance test
   to `tools/ci/test/no-torrent-tests.test.mjs`. A suite that runs tests needs a content check of its files.
3. Pin every action to a full commit sha, run project commands with `runuser -u golpo --`, and keep the token read-only.
   Put the job before `prerelease`, and add its name to `needs` of that job in `ci.yml` and in `tools/ci/prerelease-job.yml`.
4. Run `node --test tools/ci/test/no-torrent-tests.test.mjs`. A new workflow is unproven until it has run on GitHub;
   an agent never pushes for that, the owner does.

Related: the `tools/ci/test/toolchain_test.sh` test keeps the install scripts and the Containerfile in step; goldens are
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
| `packages/golpo_core/test/fuzz/text_formats_fuzz_test.dart` | EPUB, MOBI (and KF8) and TXT book files, through the ingest worker | add-companion-texts 2.21 (TXT-221) |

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
   `dart test` in a package runs the fuzz tests too (10,000 cases, some minutes): use `-x fuzz`.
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
   test that asserts today's behaviour, and turn that test around when the finding is fixed (see
   `test/install/archive_reader_findings_test.dart`).

### What the text format fuzz test does

`packages/golpo_core/test/fuzz/text_formats_fuzz_test.dart` feeds untrusted book files through `runTextPrepareJob`, the
worker half of the real ingest pipeline (copy, sniff, archive guard, DRM check or decoding, the production converter,
the chapter cache), over a real temporary directory, with the converter wrapped so that a throw cannot hide behind the
pipeline's own "corrupt" refusal. Every 20 seeds give EPUB 8 cases, MOBI and KF8 7, TXT 5 (it prints cases per format).
A case starts from a valid book built in code (EPUB with navigation document or NCX, images, CSS, links and notes;
MOBI 6, KF8, combined and bare PalmDOC books with no, PalmDOC or HUFF/CDIC compression, EXTH, INDX and FDST records; a
text with chapter headings) and applies zero to three mutations by structure (about 45 for EPUB: zip entries and names,
duplicates, nested archives, ratio bombs and size lies, DRM files, container, package, spine, manifest and href damage,
over-limit documents, navigation and NCX that are deep or cyclic, XHTML injections of scripts, handlers and remote
references, broken nesting, huge attributes, entities and entity definitions, namespaces, encodings, deep nesting, limit
stress, CSS and image damage; about 30 for MOBI: the PalmDB record table, header fields and lengths, DRM and encoding
and compression codes, EXTH, PalmDOC and HUFF/CDIC data, trailing-byte flags, INDX, FDST and KF8 tables; about 20 for
TXT: encodings and BOMs, invalid UTF-8, NULs, long lines, no or only line breaks, odd white space, thousands of
headings), plus byte-level damage on the finished file. Each mutation says whether the rules certainly refuse it,
certainly accept it or leave it open; the run prints those counts, the accepted and refused counts per format and per
mutation kind, and the refusals by reason. The property: the book is accepted and then read back and checked without
the parsers' limit code (chapter count, text size, block, span and link counts, nesting, link targets, stored images and
their size, no planted script, handler or remote content in any cache file), or it is refused with a `TextRefusal`;
a throwing converter, a caught internal error reported as a refusal, a refusal of a book the rules accept, an
acceptance of a file the rules refuse, a case over 30 seconds (the parse budget itself is the documented 60 s), a file
outside the case directory or resident memory over 3 GiB fails. It does not run in `make check`: `tools/test.sh` and
`make bdd` pass `-x fuzz` for `golpo_core`, and `make fuzz` finds it by its tag.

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

### What the shim fuzz test does

`shim_fuzz_test.dart` runs generated JavaScript through the vendored QuickJS and its C shim under the real limits, and
looks for native crashes, hangs and broken limits. About nine cases in ten drive the sandbox directly (the shim's own
entry points, with a scripted host and low limits of 2 to 16 MiB of heap, 32 to 512 KB of stack and 20 to 300 ms of CPU, so
a case takes milliseconds); one in ten goes through the real worker isolate (`PluginRuntime`) with a scripted host and a
cancel or dispose in the middle. A case is built from its seed alone, so `FUZZ_SEED=<n>` replays it; its source is the
saved input (`build/fuzz/shim-<seed>.bin`). Most programs come from small grammars and are valid by construction (a
syntax error in one fails the case); fewer are token-level and byte-level damage of such programs, which the parser may
refuse (counted). The grammar aims at the shim's surface: host calls with odd arguments and answers (in order, reversed,
late, never, invalid, over the limits), promises settled in odd orders and thenables, results that are cyclic, 31, 32 and
33 deep, 4999 to 5001 items, 2 MiB and 2 MiB + 1 byte, proxies, getters, `toJSON`, typed arrays, BigInt, lone
surrogates, exceptions from getters and traps, recursion, catastrophic regular expressions, allocation up to and past
the heap limit, loops near the CPU budget, prototype pollution, `eval` and `Function`, several calls in one runtime,
cancel from another thread, abandon and free in the middle, heavy engine built-ins under tiny budgets. For each kind the
generator says what the rules certainly say (an exact value, an exact refusal reason, an exact fault, no plugin code run while a value is read) or that the
outcome is open; the test counts accepted, refused, thrown, limited, parse-refused and never-settled cases and fails
when valid programs mostly do not run or damage never reaches the parser. Every case also checks, with a walk that does
not use the shim's code, that what came out is plain JSON within the byte, depth and item limits without a lone
surrogate, that a limit fault is sticky and nothing runs afterwards, that a healthy runtime still evaluates, that the CPU
used stays near the budget, that resident memory does not grow past the heap limit plus a margin in one case, and that a
fresh sandbox and a fresh runtime work. A native crash kills the process, so before every case its seed is in
`build/fuzz/shim-current-seed.txt` and its source in `build/fuzz/shim-current-input.js`; `make fuzz` reads them when a
test dies without a result line and prints the seed and the replay command (`FUZZ_SHIM_ABORT_AT=<seed>` makes the test
abort on purpose, to see that report). The default run is 10,000 cases, seeds 1 to 10000, about two minutes.

Fixed finding (PLG-215, task 1.25): the vendored engine crashed the process with a segmentation fault when the heap filled up
inside the growth of one object's property table (`resize_properties` took the shape off the GC list and then raised the
out-of-memory error, which can run the GC). Local patch `tools/quickjs/patches/0002-oom-shape-gc-list.patch` (with the audit of
every similar place in its header) fixes it; `test/native/oom_shape_test.dart` proves a sweep of heap limits from 1 to 8 MiB ends in
the memory fault, and the generator emits those programs again.

Fixed finding (PLG-215, task 1.26): the CPU budget and the cancel flag were polled only by the interpreter, every few thousand
instructions, so a loop whose every iteration was one heavy call (`host.log.info(x, 'x'.repeat(2097150))` 300 times) ran 1.5 s of
CPU under a 30 ms budget without a fault. Every native function a plugin can call now goes through `guarded_native` in
`native/golpo_qjs.c`, which checks both on entry and on exit and raises the same sticky, uncatchable fault as the interpreter;
`test/native/native_call_limits_test.dart` (one budget and one cancel test per family) and `native_entry_guard_test.dart` (no
function is registered around the guard) prove it. The generator no longer caps the strings it hands to the host, and the
`FUZZ_SHIM_KNOWN_CRASHES` switch is gone.

Fixed finding (task 1.28): one call of an engine built-in was not polled inside, so a `sort` without a comparator, `reverse` on a
sparse array of length 2^32 - 1 or a long `padEnd` ran past the budget until the engine returned, some of them for ever. Local
patch `tools/quickjs/patches/0003-poll-in-long-builtins.patch` polls in those loops, and makes a built-in that swallows the fault (a
promise executor) end the call. `test/native/builtin_sweep_test.dart` proves it in every `make check`: more than 600 calls with
hostile input at the shipped heap and stack limits, in child processes with a hard time limit, must end within 250 ms of CPU
time after a budget (measured: 35 ms for the worst one, below 10 ms for nearly all), and a sample of them after a cancellation.
The generator's `builtin` kind runs the same calls at random sizes with budgets of 1 to 60 ms, bare and inside something that
swallows exceptions, so that the fault lands inside the patched loops.
What still cannot be interrupted, because it cannot stop half way: the last pass of the compiler over a very long source, freeing
a large object graph, a garbage collection, and one copy of a block of memory. All of them are bounded by the heap limit.
After an engine upgrade, or a change of the patch, run the thorough form, which places nine budgets inside every call (some
minutes, from `packages/golpo_plugin_host`): `fvm dart run test/native/builtin_sweep_child.dart full`. `tool/sanitize.sh` runs
the shim and the engine under AddressSanitizer with a leak check of the engine's heap (macOS too).
