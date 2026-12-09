# Traceability check

`make trace` (or `node tools/trace/trace.mjs`) compares OpenSpec scenarios with
feature scenarios by normalised name (`normalise.mjs`).

Enforced capabilities: every capability with an archived spec in
`openspec/specs/`, plus each `<change>:<capability>` line of
`tools/trace/in-progress.txt` (`#` comments allowed; a missing file means none).
Capabilities of active changes that are not listed are reported as "not yet
enforced" and never fail.

For each enforced capability every spec scenario (REMOVED sections ignored)
needs a scenario under `features/<capability>/`. `@wip <task-id>` scenarios
count as covered and are listed as deferred. Feature scenarios without a spec
scenario (unless tagged `@extra`) and feature directories matching no
capability are warnings. Duplicate normalised names within a capability's spec
or features are errors.

Options: `--root <dir>` (default: ancestor holding `golpo.board.md`, else cwd),
`--json`.

Exit codes: 0 covered; 1 missing scenarios or duplicates; 2 usage or
configuration error (bad option, malformed `in-progress.txt`, listed spec
missing).

Unit tests: `npm --prefix tools test -- trace`.
