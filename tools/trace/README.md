# Traceability check

`make trace` (or `node tools/trace/trace.mjs`) compares OpenSpec scenarios with
feature scenarios by normalised name (`normalise.mjs`).

Enforced capabilities: every capability with an archived spec in
`openspec/specs/`, plus each `<change>:<capability>` line of
`tools/trace/in-progress.txt` (`#` comments allowed; a missing file means none).
Capabilities of active changes that are not listed are reported as "not yet
enforced" and never fail.

For each enforced capability every spec scenario (REMOVED sections ignored)
needs a scenario under `features/<capability>/`. `@wip @<task-id>` scenarios
count as covered and are listed as deferred with their task id; `@host` and
`@owner-run` scenarios count as covered and are listed too (rules in
`tools/bdd/tags.mjs`). A `@wip` without a task id fails, and so does any `@wip`
scenario in an archived capability (one with `openspec/specs/<capability>/spec.md`).
Feature scenarios without a spec
scenario (unless tagged `@extra`) and feature directories matching no
capability are warnings. Duplicate normalised names within a capability's spec
or features are errors.

Options: `--root <dir>` (default: ancestor holding `golpo.board.md`, else cwd),
`--json`.

Exit codes: 0 covered; 1 missing scenarios, duplicates, a feature tag error (`@wip` without a task id, or a scenario with no layer tag; the rule is in `tools/bdd/tags.mjs`) or `@wip` in an archived capability; 2 usage or
configuration error (bad option, malformed `in-progress.txt`, listed spec
missing).

Unit tests: `npm --prefix tools test -- trace`.

## Threat traceability

`tools/trace/threat-trace.mjs` (run by `make trace` and by the `trace` step of
`make check`) reads the T-rows of the threat model table under `### D12` in
`openspec/changes/add-plugin-runtime/design.md` and fails when one has no live
Dart test whose title carries its id as a whole word (`group('... (T5)', ...)`).
Scanned: `packages/golpo_plugin_host/test` and `packages/golpo_core/test`.
Comments, `skip:` tests and tests inside a skipped group do not count. A title
naming an id that is not in the table fails. A missing D12 heading, table or
T rows fails. Unit tests: `node --test tools/trace/test/threat-trace.test.mjs`.
