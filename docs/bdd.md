<!-- docs-check -->
# Behaviour-driven development in Golpo

Every behaviour of Golpo is written down first as a scenario in an OpenSpec change (`openspec/changes/<change>/specs/<capability>/spec.md`, headings
of the form `#### Scenario: <name>`). The same scenario is then written as a Gherkin feature file under `features/<capability>/`, and a step
definition makes it executable. Two commands keep the three in line:

- `make bdd` runs every feature file and writes a result file.
- `make trace` checks that every specified scenario has a feature scenario with the same name.

Both are part of `make check`. This page describes how they work today. The authoritative sources are `tools/bdd/`, `tools/trace/`,
`packages/golpo_bdd/` and the step folders named below; if this page and the code ever disagree, the code is right.

## The three layers

Every scenario needs a layer tag, and `make trace` and `make bdd` fail on a scenario that has none. Put the tag on its `Feature:` line (a tag line above
`Feature:` applies to every scenario in the file) or on the scenario itself. `@owner-run` and `@wip` scenarios need one too. The tag says which suite executes
it (for a deferred scenario, which suite will run it once it is real).

| Layer tag | What it tests | Where the steps live | Runner |
| --- | --- | --- | --- |
| `@domain` | Pure Dart logic, no Flutter | `packages/golpo_core/test/steps/` and `packages/golpo_plugin_host/test/steps/` | a small Gherkin runner in `packages/golpo_bdd`, started by `test/bdd/domain_features_test.dart` in each of the two packages |
| `@widget` | Screens and widgets | `app/test/steps/`, one step per file | `flutter test` on tests generated into `app/test/bdd/` |
| `@tooling` | The command line tools, scripts and documentation checks | `tools/test/steps/*.steps.js` | cucumber-js (`tools/cucumber.cjs`) |

Which Dart package runs a `@domain` feature is decided by its capability folder alone (`domainSuiteOf` in `packages/golpo_bdd/lib/src/domain_suite.dart`): the
plugin runtime capabilities (`plugin-package`, `plugin-sandbox`, `plugin-host-api`, `plugin-management`, `plugin-open-library`) run in `golpo_plugin_host`, every
other capability in `golpo_core`. A feature file therefore always has exactly one owner.

## Where things live

- `features/<capability>/*.feature`: the only place feature files are written. The folder name is the OpenSpec capability name.
- `app/test/bdd/features/`: generated copies of the `@widget` features (see below). Never edit them.
- `app/test/bdd/**/*_test.dart`: the widget tests generated from those copies. Never edit them.
- `app/test/steps/`: widget step files. The generator creates a stub for each new step; you replace the stub.
- `packages/golpo_core/test/steps/steps.dart` and `packages/golpo_plugin_host/test/steps/steps.dart`: the domain registries (`buildDomainRegistry`, `buildHostDomainRegistry`).
- `tools/test/steps/`, `tools/test/support/`: the cucumber-js steps and the World (fixture repositories, command runners). See `tools/test/README.md`.
- `tools/bdd/`: the runner, the tag rules and the sync script. `tools/trace/`: the traceability check.

## Generated widget copies and Dart step stubs

The widget generator (`bdd_widget_test`, driven by `build_runner`) cannot read files outside the `app/` package. So
`tools/bdd/sync-features.sh` copies every feature whose tag line carries `@widget` into `app/test/bdd/features/` (with a "Generated copy" notice on the first line and the
task id after `@wip` removed, so that Flutter sees one tag, `@wip`), removes copies whose source is gone, runs the generator and formats the output. The generator
also writes a stub in `app/test/steps/` for every step that has no file yet. Existing step files are never overwritten.

```sh no-check
bash tools/bdd/sync-features.sh          # regenerate copies, tests and new stubs
bash tools/bdd/sync-features.sh --check  # change nothing; exit 1 and list what is stale
```

Run the first form after any change to a `@widget` feature file and commit the result. `--check` runs the real generation, compares it with what is committed and
restores the tree; `make bdd` runs it first and refuses to run the widget suite when it fails. The script rewrites `app/test/steps` for a moment, so do not run
it while a `make check` is running in the same checkout.

## Running the suites

```sh no-check
make bdd                      # all three suites, always; exits non-zero on any failure
node tools/bdd/run.mjs        # the same thing, without make
```

`make bdd` prints a per-feature summary, then lists what was deferred, owner-run and host-skipped, then anything not passing with its first failing step, and finishes
with a `Total:` line and `bdd: PASS` or `bdd: FAIL`. The machine-readable result is `build/bdd/results.json`:

```text
{ generatedAt, summary: {total, passed, failed, pending, skipped, undefined, ambiguous, deferred, ownerRun, hostSkipped},
  suites: [{ suite, summary, error, results: [
    { capability, feature, scenario, file, line, tags, status, taskId, failingStep, message } ] }] }
```

`error` is set when a suite could not run at all (that also fails the run). `status` is one of `passed`, `failed`, `pending`, `skipped`, `undefined`, `ambiguous`
and, from the tag rules below, `deferred`, `owner-run` and `host-skipped`. The run fails on `failed`, `pending`, `undefined` and `ambiguous`, on a suite that could not
run, and on a `@wip` without a task id.

To work on one layer, run its own test runner directly. These need the toolchain set up by `make setup`:

```sh no-check
cd packages/golpo_core && fvm dart test test/bdd/domain_features_test.dart --timeout 30s   # domain steps of golpo_core
cd app && fvm flutter test test/bdd --exclude-tags 'wip || owner-run'                       # widget scenarios
npm --prefix tools test -- --name "Missing feature scenario"                               # one tooling scenario by name
```

Environment overrides used by the tooling tests: `GOLPO_BDD_ROOT` (directory whose `features/` is read and where the result file is written), `GOLPO_BDD_SUITES`
(comma list, default `domain,widget,tooling`) and `GOLPO_BDD_TOOLING_IMPORT` (replaces the tooling step globs).

## Tags

The tag rules live in one file, `tools/bdd/tags.mjs`, used by the runner, by the tooling suite and by the traceability check. The Dart domain runner repeats
them in `shouldSkip` (`packages/golpo_bdd/lib/src/runner.dart`); the two must be kept in step.

| Tag | Where | Effect |
| --- | --- | --- |
| `@domain`, `@widget`, `@tooling` | `Feature:` line or scenario | Layer: picks the suite that runs the scenarios (see above). Required on every scenario, inherited from the Feature or not; a scenario with none is an error. |
| `@wip @ABC-123` | scenario or feature | Deferred. The scenario is not executed and is listed under its task id. The task id is the one that will implement it. `@wip` alone is an error. `@wip ABC-123` (without the second `@`) is read the same way by the trace parser, but write `@wip @ABC-123`: plain Gherkin cannot carry a bare argument. `@wip` wins over the other deferral tags. |
| `@host` | scenario or feature | Runs on the host. When `GOLPO_IN_CONTAINER=1` (set inside the dev container) it is skipped and reported as `host-skipped`. Use it for scenarios that need podman, macOS or a toolchain the container does not have. |
| `@owner-run` | scenario or feature | Never executed by `make bdd` or CI; listed as `owner-run`. Use it for scenarios that need a real device or a person. |
| `@extra` | scenario | A feature scenario that has no spec scenario on purpose. It is not reported as an orphan by `make trace`. |
| `@security` | scenario | A security regression: the generated or domain test also gets the test tag `security` (`dart test --tags security`). For companion texts, `packages/golpo_core/test/security/companion_security_index_test.dart` checks that the right scenarios carry it. |
| `@<capability>` (for example `@downloads`) | `Feature:` line | A label naming the capability folder. Nothing in `tools/` reads it, but Flutter tags the generated widget test with it, so every capability that has `@widget` features must be declared under `tags:` in `app/dart_test.yaml`. |
| `@e2e`, `@android`, `@ios` | `Feature:` line or scenario | Descriptive labels only (a journey that crosses tools; an Android or iOS build step). Nothing reads them. |

Details of the three that change what runs:

- Deferred (`@wip`) scenarios are never executed, but the feature files are still read, so a malformed file fails the run. In the widget suite the
  generated tests are excluded with `flutter test --exclude-tags 'wip || owner-run'` (plus `host` in a container), and `make bdd` lists the excluded scenarios from
  the feature files. In the tooling suite a `Before` hook (`tools/bdd/tooling-skip.js`) skips them.
- A scenario that is `@wip` and `@owner-run` is reported as deferred.
- `make bdd` and `make trace` both fail on a `@wip` with no valid task id (`^[A-Za-z]+-\d+$`), printing the file and line.

## How deferred and owner-run scenarios are reported

`make bdd` ends with these sections, when they are not empty:

```text
Deferred (@wip), 12:
  ABC-123:
    domain: <feature> / <scenario> (features/<capability>/<file>.feature:<line>)
Owner-run (@owner-run), 3:
  widget: <feature> / <scenario> (...)
Skipped (host-only, @host in the container), 1:
  tooling: <feature> / <scenario> (...)
```

`make trace` prints its own lists with the same three headings (`Deferred (@wip)`, `Owner-run (@owner-run)`, `Host-only (@host)`), one line per scenario with the
capability and file position. Deferred, owner-run and host-only scenarios all count as covered for traceability. They are visible, not hidden: a deferred
scenario stays in the list until its task removes the tag.

## Writing a step

A step belongs to the layer of its feature file. Reuse an existing step whenever one says the same thing: step patterns are shared by every feature of the
layer, a second definition with the same text makes scenarios fail as ambiguous, and `git grep` for the wording in the step folder is cheap.

- **Domain.** In a file under `test/steps/` of `golpo_core` (or `golpo_plugin_host`), write a `registerXxxSteps(StepRegistry registry)` function, call it from `buildDomainRegistry`
  in that package's `steps.dart`, and define steps with `registry.define('the user picks {int} minutes', (ctx, args) { ... })`. Parameters are `{string}`, `{int}`, `{double}`,
  `{word}`, or pass a `RegExp`. The `ScenarioContext` `ctx` is new for every scenario; keep state in `ctx.state`, and read a doc string or table from `ctx.docString` and `ctx.table`.
  The keyword (Given, When, Then) is not part of the pattern. Throwing or failing an `expect` fails the scenario.
- **Widget.** One step per file in `app/test/steps/`, named from the step text (`a_back_control_returns_to_the_previous_place.dart`) with a function of the same name in camel case that
  takes a `WidgetTester` (plus the step's parameters). The generator writes the first version; edit it. Shared helpers go in `app/test/support/`. A test that builds the
  app scope without the app's own test harness must override the connectivity provider (`quietConnectivityOverride()` in `app/test/support/shell_harness.dart`).
  A test that taps a row far down a long list must scroll to it first. For a control of Settings use
  `openSettingsSection` of `app/test/support/settings_section.dart`, which goes over the overview to the section's page.
- **Tooling.** In `tools/test/steps/<capability>.steps.js` with `Given`, `When` and `Then` from `@cucumber/cucumber`, using the World helpers listed in `tools/test/README.md`
  (`createFixtureRepo`, `writeSpec`, `writeFeature`, `run`, `assertExitCode` and so on). Prefer parameterised steps: cucumber fails on ambiguous ones.

Steps that are shared by several capabilities go in the shared registry file or support folder of their layer, not in the file of the first capability that needed them. A step that
is used by one deferred scenario and one live scenario must be a real, generic implementation, not a stub.

### Stubs

A step that has no implementation yet is a stub that fails when run, so a scenario cannot go green by accident:

- Domain: `throw UnimplementedError('<step text>')`.
- Widget: generated as `throw UnimplementedError('Step not implemented: <step text>')`.
- Tooling: throw an `Error` such as `pending (ABC-123): <step text>`, or return `'pending'`; cucumber counts a pending step as not passing, so it fails `make bdd` exactly as a failing step does.

Only deferred scenarios may reach a stub, because `@wip` scenarios do not execute. If a live scenario fails with such a message, either a `@wip` tag was removed too early or a step it
shares with a deferred scenario was never made real.

## From `@wip` to green

1. The scenario exists with `@wip @ABC-123`, its steps are stubs, and `make bdd` lists it as deferred.
2. Implement the behaviour and make each step real. For a widget scenario run `bash tools/bdd/sync-features.sh` after editing the feature file, never before the step files exist.
3. Remove the `@wip @ABC-123` pair from that scenario (and only that one). Do not rename the scenario: its name is the link to the spec.
4. Run the layer's suite alone while you work, then `make bdd`. The scenario now runs and must pass.
5. Run `make trace`. A scenario that stays covered after losing `@wip` simply leaves the deferred list.

Never weaken a step or put a `@wip` tag back to make a run pass.

## Traceability

`make trace` (the same as `node tools/trace/trace.mjs`; exit codes below) compares the spec scenarios of OpenSpec with the scenarios under `features/` by
**normalised name** (lower case, white space collapsed, punctuation removed; see `tools/trace/normalise.mjs`). A feature scenario named like its spec scenario covers it; a
heading edited in only one place breaks the link.

```sh
make trace
```

### Enforced and not yet enforced

A capability is **enforced** when it has an archived spec under `openspec/specs/`, or when a line `<change>:<capability>` for it is listed in `tools/trace/in-progress.txt`
(comments with `#` are allowed). For an enforced capability every spec scenario (sections marked REMOVED are ignored) needs a feature scenario under `features/<capability>/`.

A capability of an active change that is not listed is **not yet enforced**: the report lists it with its scenario count under "Not yet enforced" and it can never fail the check.
The change that writes the feature files of a capability adds its line to `in-progress.txt` in the same commit, and only when the capability's feature files cover every one of
its spec scenarios (new scenarios start `@wip`). Once listed, a scenario missing from `features/` fails the gate.

### Orphans

An **orphan** is a feature scenario in an enforced capability with no spec scenario of the same normalised name, usually left behind by a rename. It is a warning, not a failure. A
scenario that is meant to have no spec counterpart carries `@extra`. A feature folder that matches no capability (an unspecified folder, or a typo in the folder name) is also only a warning.

### Messages and fixes

| Output | Exit | Meaning and fix |
| --- | --- | --- |
| `Missing feature scenarios:` with `<capability>: <name>`, `requirement`, `spec: <path>:<line>` and `expected under: features/<capability>/` | 1 | A spec scenario has no feature scenario. Add it, usually first as `@wip @ABC-123`, with the exact name of the spec heading, in a file under the folder shown. If the spec was renamed, rename the feature scenario to match. |
| `Duplicate scenario names (error):` (kind `spec` or `feature`) | 1 | Two scenarios of one capability normalise to the same name. Rename one (a spec name goes through the spec). |
| `Feature tag errors (error; ...):` with `<file>:<line>: <scenario> (<message>)`; `make bdd` prints `Tag errors:` with `<file>:<line>: <scenario>: <message>` | 1 | Either message is about one scenario. `no layer tag: add @domain, @widget or @tooling to the scenario or its Feature`: add the layer the scenario runs in, on the scenario or on its Feature line (`@owner-run` is no exemption). `@wip needs a task id`: write `@wip @ABC-123` using the task id that will implement the scenario. |
| `@wip in an archived capability (error, remove the tag or finish the work):` | 1 | A capability with an archived spec is finished work and cannot carry deferred scenarios. Make the scenario real or remove it. |
| `Warnings:` `orphan feature scenario ...` | 0 | Rename the scenario to its spec name, add the scenario to the spec, or tag it `@extra`. |
| `Warnings:` `feature directory matches no capability: ...` | 0 | Rename the folder to the capability name. |
| `trace: unknown argument "..."`, `trace: --root needs a directory` | 2 | A bad option; the options are `--root <dir>` and `--json`. |
| `trace: tools/trace/in-progress.txt:<n>: expected "<change>:<capability>", got "..."` | 2 | A malformed line in `in-progress.txt`. |
| `trace: tools/trace/in-progress.txt:<n>: spec file openspec/changes/<change>/specs/<capability>/spec.md does not exist` | 2 | A listed capability has no spec file: fix the line. |

The last line of a run is `OK: ...` or `FAIL: ...` with the totals (enforced, not yet enforced, covered, deferred, owner-run, host-only, missing, orphans, duplicates, tag errors). `--json` prints the
whole report as JSON.

A usage error is exit 2, for example:

```sh expect-exit=2
node tools/trace/trace.mjs --no-such-option
```

## Common failures

- **A stub that throws.** A message such as `Step failed: Given the user picks 5 minutes ... UnimplementedError: Step not implemented: ...` (or `pending (ABC-123): ...`) means the scenario
  reached a step nobody implemented. If the scenario should still be deferred, put `@wip @ABC-123` back only if it was never green; otherwise implement the step.
- **A feature copy out of date.** `widget feature copies or generated tests are stale; run: bash tools/bdd/sync-features.sh` followed by a list of differing files. Run the script without `--check`
  and commit the changed files. In `make bdd` it appears as `widget feature copies are stale` under "widget suite: COULD NOT RUN".
- **A missing step.** Domain: `Undefined step: "<text>" (<file>:<line>)` with a snippet to paste. Tooling: cucumber reports the step as undefined. Widget: `no generated widget test ran for
  this scenario`, which means the copy or generated test is missing for that scenario; run the sync script. Define the step in the right folder for the layer.
- **An ambiguous step.** `Ambiguous step: "<text>" ... matches N step definitions:` lists the patterns. Delete or narrow one; do not define the same wording twice.
- **A tag error.** `Tag errors:` followed by `<file>:<line>: <scenario>: @wip needs a task id, e.g. "@wip @FND-208"` stops `make bdd` before any suite runs.
- **A description line that parses as a step.** A line in a feature description that starts with Given, When, Then, And or But is read as a step. Reword it.
- **A timing budget.** Tests that assert a time use the shared budget helper (`budget(...)` from `package:golpo_bdd/performance_budget.dart`, reached from the app through
  `app/test/support/performance_budget.dart`), never their own factor. On CI (`CI` set) the budget is 1.5 times the reference. `tools/check.sh` (`make check`) sets `GOLPO_GATE=1` because the
  gate runs many suites at once; a few timing tests read it and use a looser reference there than when run alone. If a timing test fails only inside a full `make check`, run the file alone;
  if it passes alone, the machine was busy.
- **The widget suite is silent for minutes.** It runs through a watchdog (`tools/test-watch/`) that prints progress and names tests that make no progress for five minutes.

## Worked example: adding one scenario

Suppose the spec of an existing capability gains this scenario in its `spec.md`:

```text
#### Scenario: Pausing from the lock screen
```

1. **Write the feature scenario** with the same name under `features/<capability>/`, in a file that already carries the right layer tag (here `@domain`), deferred because nothing implements it yet:

   ```text
   @wip @ABC-123
   Scenario: Pausing from the lock screen
     Given a book is playing
     When the user presses pause on the lock screen
     Then playback is paused
   ```

2. **Check traceability.** `make trace` must report the capability with no missing scenarios and list the new one under `Deferred (@wip)` with `[ABC-123]`. If the capability is not enforced
   yet, it is enough that the spec and the feature are written.
3. **Add stubs** for any step no existing step covers. For a domain scenario add `registry.define(...)` entries that `throw UnimplementedError(...)` in the capability's step file; for a widget scenario run
   `bash tools/bdd/sync-features.sh` and commit the new copy, generated test and stub files; for a tooling scenario add `Given`/`When`/`Then` functions that throw. Reuse steps that already exist.
4. **Run `make bdd`.** The scenario is deferred, everything else is unchanged, and the run passes.
5. **Later, implement it.** Write the code and make the steps real. Remove `@wip @ABC-123` from the scenario, run the layer's suite and then `make bdd`: the scenario passes and leaves the
   deferred list. For a widget feature run the sync script again, since the copy carries the tag.
6. **Finish with `make check`**, which runs format, analyze, tests, `make bdd` and `make trace` together.

## Related

- `tools/bdd/README.md`, `tools/trace/README.md`, `tools/test/README.md`: the tool READMEs.
- `docs/ci.md`: how CI runs the same gate.
- `openspec/changes/bootstrap-foundation/design.md` (decisions D6 and D7): why the harness is built this way.
