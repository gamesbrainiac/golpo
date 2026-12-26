# Design

## Context

Empty repository. Product decisions are fixed in `openspec/config.yaml`. This change builds the platform that five feature changes and many parallel agents will stand on, so its choices optimise for reproducibility, fast feedback and small, verifiable tasks. See proposal.md for motivation and the specs for requirements.

## Goals / Non-Goals

**Goals:**
- A fresh clone reaches a passing `make check` with either the pinned local toolchain or only podman.
- Spec scenarios, feature scenarios and tests stay linked automatically.
- Agents can work in parallel without stepping on each other and on the cheapest adequate model.

**Non-Goals:**
- Release signing, store publishing, crash reporting and analytics.
- Running an Android emulator or iOS simulator UI test farm in CI (device-level end-to-end tests arrive with the playback change, which needs them).

## Decisions

### D1. Monorepo with a Dart workspace
`app/` (Flutter), `packages/golpo_core/` (pure Dart), later `packages/golpo_plugin_host/`. Dart pub workspaces resolve one lockfile. Pure-Dart core keeps most tests off the Flutter engine and makes them fast.
Alternative: single Flutter package. Rejected: domain logic would depend on Flutter and tests would be slower; agents would collide in one package.

### D2. Make as the only entry point
`Makefile` at the root delegates to `tools/` scripts. Hooks, CI and agents call `make` targets only, so there is one definition of each gate. `container-<target>` wraps `podman run --rm -v $PWD:/work:Z golpo-dev make <target>`.
Alternative: melos scripts or `just`. Rejected: make is present everywhere including CI images and needs no bootstrap.

### D3. Version pinning
`.fvmrc` pins Flutter (FVM locally, plain SDK in the image), `.tool-versions` pins Node and lefthook, `tools/versions.env` is read by both the `Containerfile` and `make setup`'s doctor script and also pins `BOARDY_REF` (a commit of gamesbrainiac/boardy), installed in the image and by `make setup`. Minimum iOS is 16.1.

### D4. Podman image
`Containerfile` on a Debian slim base: Flutter SDK, Android cmdline-tools, platform and build-tools for the pinned API level, JDK 17, Node, lefthook, gitleaks. Pub and Gradle caches are pre-warmed in a layer keyed by lockfiles. Runs rootless with a non-root user. CI does not use this image: podman is for local runs, and GitHub Actions runs its small set of checks in a plain Debian container with the toolchain installed by `tools/ci/install-toolchain.sh` from the same pin files, building and pushing no image (owner decisions 2026-12-23 and 2026-12-26).
iOS cannot be built in a Linux container; `make build-ios-store` runs natively on the developer's Mac.

### D5. App shell
`go_router` with a `StatefulShellRoute` for four branches (keeps per-tab state). Riverpod for state. Theme defined once in `app/lib/theme/` from design tokens in `packages/golpo_core/lib/design/tokens.dart` (colour values from the mockups); Sora and Inter bundled as assets, not fetched at runtime. Theme mode persisted with `shared_preferences` until Drift arrives in `add-library`.

### D6. BDD harness
Feature files live in top-level `features/<capability>/*.feature`. `bdd_widget_test` with `build_runner` generates widget tests for UI capabilities into `app/test/bdd/`; a small pure-Dart Gherkin runner in `packages/golpo_core/test/bdd/` executes domain-level features without Flutter. A feature opts into the layer with a `@domain` or `@widget` tag. Steps live in `app/test/steps/` and `packages/golpo_core/test/steps/`. build_runner cannot read files outside the `app/` package, so `tools/bdd/sync-features.sh` copies `@widget` features into `app/test/bdd/features/` and CI checks the copy is current. Tags: `@wip <task-id>` (skipped, listed, keeps main green), `@host` (skipped when `GOLPO_IN_CONTAINER=1`, for scenarios that need podman or macOS) and `@owner-run` (needs a device; skipped and listed).
Capabilities whose behaviour is tooling (dev-environment, quality-gates, bdd-traceability, agent-workflow) are tagged `@tooling` and executed by a Node-based cucumber-js suite in `tools/test/` that shells out to the real commands against fixture repositories.
Alternative: `flutter_gherkin` with integration_test only. Rejected: needs a device for every scenario, too slow for a gate that runs on every change.

### D7. Traceability check
`tools/trace/` (Node, no network): parses `#### Scenario:` headings from `openspec/specs/**` and from capabilities listed in `tools/trace/in-progress.txt`, parses `Scenario:` and `Scenario Outline:` from `features/**`, normalises names (lowercase, collapse whitespace, strip punctuation), and compares per capability. A capability is added to `tools/trace/in-progress.txt` (`<change>:<capability>` lines) by the task that writes its feature files, which is how "red before green" is enforced without breaking main: once listed, every spec scenario of that capability needs a feature scenario, tagged `@wip <task-id>` until it passes.

### D8. Hooks and CI
What runs where (owner decisions of 2026-12-26):
- **On commit**: `lefthook.yml` runs the secret scan (gitleaks) and nothing else.
- **Before a push to `main`**, on the developer's Mac, by the lead: the full `make check`; `make build-check` (Android and, when an iOS-relevant path changed, iOS; task 7.4); `make audit`; `make e2e-android` when a tablet is connected; `make push-report` (task 7.7), whose list is shown to the owner and does not hold the push up. The owner gives the word for each push.
- **On GitHub Actions**, on every push to `main`: format, analysis, traceability, plugin docs, SDK, mock store (`.github/workflows/ci.yml`, `docs/ci.md`). No test about BitTorrent, torrent links or debrid providers may run on a hosted service; `tools/ci/no-torrent-tests.mjs` enforces it with an allowlist.
- **Before a release**, on the Mac: also `make coverage`, `make fuzz`, `make e2e-ios` and `make record-fixtures`.

No pull request is part of this flow. Owner decisions of 2026-12-26: pull requests from outsiders get no automatic check, and iOS builds run on the Mac only, not on GitHub's Macs.
Coverage merged with `lcov`, thresholds in `tools/coverage/thresholds.json`. Licence audit by a script over `pub deps --json` and `npm ls --json` against `tools/audit/allowed-licences.txt`; vulnerabilities via `osv-scanner`. Guardrails are checks plus conventions: `make push-report` lists changed guardrail files, deleted tests and new skip markers for the owner without holding the push up (owner decision of 2026-12-26; the residual risk is that a weakened rule is noticed only after the push); squash-only merges and branch deletion are applied by `tools/ci/repo-settings.sh`. `CODEOWNERS` documents guardrail paths and the owner.

### D9. Board sync and ids
`tools/board/sync.mjs` parses each active change's `tasks.md` (checkbox line, number, title, and the `(verify: …; model: …; depends: …)` suffix required by `config.yaml`). Board id = `<PREFIX>-<group><two-digit task>` (task 2.3 of bootstrap-foundation is `FND-203`); prefixes are declared in `tools/board/prefixes.json` (FND, LIB, PLY, PLG, SRD, REF, TXT, OPN; one per change in dependency order). New tasks are created with `boardy add --id`, then group, tags, dependencies and acceptance items are written through the CLI where supported; fields the CLI cannot set are written in a single locked pass that refuses to run while any task holds a live lease. Readiness: a task with all dependencies done is moved backlog → ready with `boardy move`.

### D10. Orchestration and model routing
The orchestrator is the lead Claude Code session. Loop: `make board-sync` → `boardy list --json` ready tasks → start one subagent per task with the Agent tool on the task's model tier, in a git worktree, with the standard brief from `AGENTS.md` → on completion record tokens with `boardy agent usage` → sync again. Concurrency cap is the active column's WIP limit (start at 4). Escalation and review rules as specified.

### D11. Jev helper
`tools/jev/` (Node, TypeSafe JS SDK). All question wording, options, criteria and thresholds live in one module, `tools/jev/questions.mjs`. Commands:
- `jev relevant --task <id> --candidates <file>`: one Noul per candidate line or path ("Does this line explain why the check failed?"); code ranks and cuts.
- `jev classify-failure --log <file>`: a Choice among `code_fault`, `test_fault`, `flaky_test`, `environment`, paired with a Noul "Does the log show any failure?".
- `jev acceptance --task <id> --diff <file>`: one Noul per acceptance item.
Thresholds 0.7 / 0.3 with the middle band reported as unsettled. Input is passed through gitleaks rules first; a hit aborts. Exit codes: 0 answered, 3 unsettled, 4 unavailable, 5 refused. Every request payload is written to `.jev/log/` (git-ignored) for audit. Live-API probing during development of the helper needs the owner's go-ahead and a budget.
Alternative: let each agent reason over raw logs. Rejected: that is the largest avoidable token cost in agent loops.

### D12. Documentation check and its fence notes
`tools/docs-check/docs-check.mjs` (`make docs-check`, not part of `make check`) runs every fenced `sh`, `bash`, `shell` or `zsh` block of a document that carries `<!-- docs-check -->` on a line of its own, each as `bash -eu -o pipefail -c` from the repo root with a minimal environment and a timeout. Before any block of a document runs, every block is scanned for refused commands (sudo, adb, container engines, device or container make targets, git push, recursive removes of `/`, `~`, `$HOME`, `*`, network installers, system or global package installs); one hit refuses the whole document.
Fence notes, owner decision of 2026-12-25: the words after the language on the opening fence line.
- `sh expect-exit=N` (N a decimal 0 to 255, no sign, no leading zero): the block must exit with exactly N. Any other code, including 0, fails, naming document, block, line, expected and actual code; a timeout still fails. Refusals still apply to the block.
- `sh no-check`: the block is shown but never run and never scanned. The output lists `SKIP <doc> block <n> line <l> (no-check)` and the summary line counts the skipped blocks, so a skipped block stays visible.
- An unknown word, two notes on one fence, a repeated note or a malformed number fails the whole document before anything runs (a typo must not silently turn a check off). Notes on blocks of a language that is not run are ignored.
Use `expect-exit` for a command shown failing on purpose (for example `make build-android` without a flavour, exit 2) and `no-check` for blocks that need a device, an emulator, a container engine or minutes of build time.

## Risks / Trade-offs

- [Flutter in a rootless podman container is slow on macOS because of the VM file sharing] → `make check` is first-class on the host with the pinned toolchain; the host run is the gate and the container is a fallback; a failure that happens only on Linux does not matter (owner decision 2026-12-26).
- [Scenario-name matching for traceability is brittle to renames] → normalisation plus a clear failure message; names are the contract and renames go through the spec.
- [bdd_widget_test code generation adds build time] → generated files are committed and regenerated only when features change; CI verifies they are up to date.
- [Jev misjudges a relevance question and an agent misses context] → unsettled band falls back to reading; the helper never gates a merge, the real gates do.
- [boardy is pre-release and its CLI may change] → all board access goes through `tools/board/`, pinned to a commit of gamesbrainiac/boardy.
- [An iOS build on the Mac takes minutes] → `make build-check` skips it when no iOS-relevant path changed since the last push.
- [The full gate runs on one machine only] → the lead runs it on the merged tree before every push, and the hosted run repeats format, analysis and traceability on a clean checkout.
- [Nothing on GitHub enforces the local gate] → each push needs the owner's word, and the push report shows what changed; the residual risk is a push made without them.
- [Cold start can only be timed on a device] → a startup test gates agents; the 2 second measurement is owner-run on the owner's Android phone.

## Open Questions

None. The repository is the private `golpo` repository under the owner's personal account and the owner is the human code owner.
