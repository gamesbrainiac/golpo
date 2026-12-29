# make bdd

`make bdd` runs the domain, widget and tooling suites (always all three), writes
`build/bdd/results.json` and prints a summary. It exits non-zero when a scenario is
failed, pending, undefined or ambiguous, a suite could not run, or a feature has
`@wip` without a task id. Work that cannot run yet is deferred explicitly with tags
(rules in `tools/bdd/tags.mjs`, mirrored by `shouldSkip` in
`packages/golpo_bdd/lib/src/runner.dart`):

- `@wip @<task-id>` (e.g. `@wip @FND-208`): not executed; listed as `deferred`, grouped by task id.
- `@host`: runs on the host; with `GOLPO_IN_CONTAINER=1` it is skipped as `host-skipped`.
- `@owner-run`: never executed by agents or CI; listed as `owner-run`.

How each suite skips: domain skips in `shouldSkip`; widget runs `flutter test
--exclude-tags` (tags declared in `app/dart_test.yaml`; the sync script drops the
task id tag from the generated copy) and lists the excluded scenarios from the
feature files; tooling skips in a `Before` hook (`tools/bdd/tooling-skip.js`, also
imported by `tools/cucumber.cjs`).

The domain suite runs in two Dart packages and merges their results: plugin runtime
capabilities (`features/plugin-*`) and the few files in `pluginHostFeatures` in `packages/golpo_plugin_host`, everything else in
`packages/golpo_core`. Both call `runDomainSuite` from the shared runner package
`packages/golpo_bdd`, whose `domainSuiteOf` gives every feature file exactly one owner.

The widget suite first runs `tools/bdd/sync-features.sh --check`; stale copies fail
the widget suite with the fix command.

## Result file

    { generatedAt, summary: {total, passed, failed, pending, skipped, undefined, ambiguous,
                deferred, ownerRun, hostSkipped},
      suites: [{ suite, summary, error, results: [
        { capability, feature, scenario, file, line, tags, status, taskId, failingStep, message } ] }] }

`capability` is the directory under `features/`; `failingStep` is the first step that
did not pass (or null); `error` is set when the suite could not run.

## Test overrides

- `GOLPO_BDD_ROOT`: directory whose `features/` is read and where `build/bdd/results.json` is written.
- `GOLPO_BDD_SUITES`: comma list, default `domain,widget,tooling`.
- `GOLPO_BDD_TOOLING_IMPORT`: comma list of cucumber import globs replacing `tools/test/support` and `tools/test/steps`.
