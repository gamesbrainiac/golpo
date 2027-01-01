# Common brief for task agents

Read this before starting a board task. The lead's task message adds the task-specific part.

## Where you work
- You run in an isolated git worktree of the repo (`git rev-parse --show-toplevel`). Work and commit only there, on the worktree's branch. Never push. Never use docker (podman only).
- Other agents work in their own worktrees at the same time. In shared files (`packages/*/lib/*.dart` barrel files, `packages/golpo_core/test/steps/steps.dart`, `tools/trace/in-progress.txt`, `app/dart_test.yaml`, root `pubspec.yaml`) make single-line additive edits only; imports and exports stay alphabetical; never reflow or reorder code you do not own.

## Setup (the worktree has no installed dependencies)
1. `git merge main` (fast-forward) so you start from the latest main.
2. `fvm flutter pub get` at the worktree root. There is no bare `dart` or `flutter`: always `fvm dart` / `fvm flutter`; scripts source `tools/lib/toolchain.sh`. One root `pubspec.lock`; never `dependency_overrides`; every package's `test` constraint must stay compatible with the `test_api` pinned by `flutter_test`.
3. `npm --prefix tools ci`
3a. `npm --prefix packages/plugin_sdk ci` (`make setup` runs it, and `make check` installs it when stale, so this is only needed for SDK work outside `make check`)
3b. `for d in plugins/*/; do npm --prefix "$d" ci; done` (each first-party plugin has its own `node_modules`; a fresh worktree has none and `make check` fails in the plugin gates without them)
4. `make check` must pass before you change anything. If it does not, stop and report the exact output.

## Board (central file; never hand-edit; never commit the worktree's copy of `golpo.board.md`)
`boardy --file /Users/nafiul/Code/golpo/golpo.board.md --agent <agent-id> <command>` where `<agent-id>` is the task id in lower case (for example `ply-106`).
- Start: `agent add <agent-id> --model <your model tier> --role builder`, then `claim <TASK-ID>`.
- `heartbeat <TASK-ID>` about every 20 minutes (the lease is 45 minutes).
- End: `check <TASK-ID> 1`, `check <TASK-ID> 2`, `log <TASK-ID> "<one line>"`, `done <TASK-ID>`.

## Finding code: use codegraph first
The repo is indexed by codegraph (a local code graph; CLI `codegraph`, version 1.6.7, telemetry off). Use it BEFORE grep, `find` or reading whole files when you need to locate a symbol, see who calls something, or judge what a change touches: one query replaces several searches and file reads. The index lives in the main checkout and describes `main`, so from a worktree always pass `-p /Users/nafiul/Code/golpo`:
- `codegraph query <name> -p /Users/nafiul/Code/golpo --limit 10` (find a class, function or method by name; `--kind class|function|method`)
- `codegraph callers <symbol> -p /Users/nafiul/Code/golpo` and `codegraph callees <symbol> -p ...` (who calls it, what it calls)
- `codegraph impact <symbol> -p /Users/nafiul/Code/golpo` (what is affected by changing it: check this before editing a shared type)
- `codegraph affected <files...> -p /Users/nafiul/Code/golpo` (test files touched by a change: run those first, before the full gate)
- `codegraph explore "<question>" -p /Users/nafiul/Code/golpo` (source and call paths for a topic in one answer; it is long, about 25 KB, so use it once at the start of a task, not repeatedly)
Then read only the files and line ranges the answer names. The index does not see your worktree's uncommitted edits or files that are new on your branch: for those, read the file directly. Generated files (`*.g.dart`) appear in results: ignore them. Never run `codegraph init`, `index`, `sync`, `install` or `upgrade` (the lead keeps the index current), and never create a `.codegraph/` folder in a worktree. If the command is missing or errors, fall back to grep and say so in your report.

## Project facts
- Decisions are in `openspec/config.yaml` (read "BDD:", "Method: BDD" and "Decisions made during implementation"); each change has `openspec/changes/<change>/design.md` (binding), `specs/<capability>/spec.md` and `tasks.md`. Board id `PLY-106` is task 1.6 of `add-playback`; prefixes: FND bootstrap-foundation, LIB add-library, PLY add-playback, PLG add-plugin-runtime, REF add-reference-plugins, SRD add-search-and-downloads, TXT add-companion-texts, OPN add-open-distribution.
- Packages: `app/` (Flutter; tests run from inside `app/`; this Flutter 3.50 uses the separate `material_ui` package, go_router 18, flutter_riverpod 3: read real APIs in the pub cache instead of relying on memory), `packages/golpo_core` (pure Dart: no Flutter imports), `packages/golpo_plugin_host`, `packages/golpo_bdd` (dev-only BDD runner and step registry).
- Gates: `make check` = format, analyze (`--fatal-infos`, strict lints, never `// ignore`), test, bdd, trace. Harness docs: `tools/bdd/README.md`, `tools/trace/README.md`, `tools/test/README.md`.

## The landing page
The project's landing page (`packages/plugin_sdk/src/docs/landing.ts`, built by `make docs-site`) shows sixteen pictures of the app that are the golden pictures of `app/test/landing/landing_pictures_test.dart`. When you change a screen that the page shows (library, player, text page, reading settings, Recap tab, the question before text is sent, sleep timer, bookmarks, search results, the plugin install prompt, downloads), that test fails until you run `make landing-shots`. Then look at the pictures and check the page's words against the change (the owner asked that the page follows the UI); details in `docs/publishing-the-docs-site.md`, "The landing page". Do not renew the pictures just to silence the test.

## BDD rules
- Feature files live in `features/<capability>/`. Scenario names equal the spec's `#### Scenario:` names exactly. Layer tags: `@domain` (pure Dart, steps in `packages/<pkg>/test/steps/`), `@widget` (copied and generated into `app/test/bdd/features/` by `bash tools/bdd/sync-features.sh`, steps one per file in `app/test/steps/`), `@tooling` (cucumber-js in `tools/test/`).
- A scenario that is not implemented yet carries TWO tags: `@wip @<TASK-ID of the implementing task>`. `@owner-run` marks device-only scenarios; `@host` marks host-only ones.
- Implementing task: remove the `@wip @<your id>` pairs for your scenarios, make their steps real (replace only the stubs those scenarios use; a step shared with a still-deferred scenario becomes a real, generic implementation), never rename scenario names; reword a step only if it is untestable as written, and report it. After changing any `@widget` feature run `bash tools/bdd/sync-features.sh`; `--check` must exit 0.
- Feature-writing task: every new step gets a stub that fails if executed (`throw UnimplementedError('<step text>')`; widget stubs `UnimplementedError('Step not implemented: <step>')`); never redefine a pattern that already exists in any step file (the registries are shared: reuse the identical existing step). The trace check enforces a WHOLE capability once it is listed in `tools/trace/in-progress.txt`: register `<change>:<capability>` only when every spec scenario of the capability has a feature scenario; if a sibling task writes the rest, do not register, prove your part with a scratch copy (`node tools/trace/trace.mjs --root <temp copy with the line added>`) and name the sibling in your report.
- A feature description line must not start with Given/When/Then/And/But (it would parse as a step).

## Finishing
- Documentation-only change (README.md and Markdown under `docs/`, nothing else): `make check-docs` exit 0 replaces `make check`. It refuses any other change.
- Verify: the task's own verify command, `make check` exit 0, `bash tools/bdd/sync-features.sh --check` exit 0, and for app changes `cd app && fvm flutter test` twice and `make build-android-host`. `git status --short` shows only intended files.
- Commit your work FIRST, then `git merge main` and re-verify. Never squash, amend, rebase or `git reset` after merging main: a squash made after a merge has reverted other tasks' work when cherry-picked. If the merge needed fixes, add them as a second commit and name both hashes in your report.
- Before reporting, run `git show --stat <your commit>` and confirm it lists only files you meant to change, with no deletions of other tasks' files and no `golpo.board.md`.
- Commit your files (NOT `golpo.board.md`) on the worktree branch, as ONE commit where possible, with a Conventional Commit subject ending in `(<TASK-ID>)`. End the message with the commit attribution trailer lines from your own session's attribution instructions (Co-Authored-By and Claude-Session lines).
- Never weaken a check, re-add a `@wip` tag, or loosen an assertion to get green. If the harness or the design blocks you, stop and report the exact output. If the design leaves a question open, choose the simplest safe option, document it in code and list it in the report.
- Report in under 170 words: worktree branch and commit hash (the single feature commit to cherry-pick), what you built (public API or files), scenarios turned green or deferred (with task ids), the `make bdd` totals line, judgement calls and residual risks.
