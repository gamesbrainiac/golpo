# make bdd

`make bdd` runs the domain, widget and tooling suites (always all three), writes
`build/bdd/results.json` and prints a summary. It exits non-zero when a scenario is
failed, undefined or ambiguous, or a suite could not run. Pending tooling scenarios
are listed but do not fail yet (task 2.7 replaces pending with `@wip <task-id>`).

The widget suite first runs `tools/bdd/sync-features.sh --check`; stale copies fail
the widget suite with the fix command.

## Result file

    { generatedAt, summary: {total, passed, failed, pending, skipped, undefined, ambiguous},
      suites: [{ suite, summary, error, results: [
        { capability, feature, scenario, file, line, tags, status, failingStep, message } ] }] }

`capability` is the directory under `features/`; `failingStep` is the first step that
did not pass (or null); `error` is set when the suite could not run.

## Test overrides

- `GOLPO_BDD_ROOT`: directory whose `features/` is read and where `build/bdd/results.json` is written.
- `GOLPO_BDD_SUITES`: comma list, default `domain,widget,tooling`.
- `GOLPO_BDD_TOOLING_IMPORT`: comma list of cucumber import globs replacing `tools/test/support` and `tools/test/steps`.
