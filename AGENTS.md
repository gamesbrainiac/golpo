# Guide for agents and contributors

This is the one guide for anyone, human or AI agent, who changes Golpo (an audiobook player for iOS and Android with a
plugin system) and knows nothing about the project yet. Read it once, then work from your task. Requirements live in
`openspec/` (the decisions in [openspec/config.yaml](openspec/config.yaml), each change's `design.md`, `specs/` and
`tasks.md`); tests live in `features/` and the packages. The detailed rules for task agents are in
[docs/agent-brief-common.md](docs/agent-brief-common.md): this guide links to it and does not repeat it.

## The loop

1. Take one task from the task list of an OpenSpec change (`openspec/changes/<change>/tasks.md`). The text in
   `tasks.md` is the valid one. If a tracking board is in use, claim the task there first; never edit the board file by hand.
2. Work on your own branch or git worktree, never on `main`. Other agents work at the same time.
3. Write the scenario first: scenario names in `features/` equal the spec's `#### Scenario:` names exactly. A scenario
   not built yet carries `@wip @<TASK-ID>`; the task that builds it removes both tags. Never weaken a check, re-add
   `@wip` or loosen an assertion to get green. More in [docs/bdd.md](docs/bdd.md).
4. Run the cheap checks on what you touched (format, analysis, the test files you changed).
5. Commit, merge `main` into your branch, and run the one final gate (below).
6. Report (below).

## Scope rules

- Change only the files your task names or needs. Shared files (barrel files, registries, the root `pubspec.yaml`) get
  single-line additive edits, in alphabetical order; never reflow code you do not own.
- No new dependency and no database schema change unless the task says so.
- Containers are podman only; no `docker` command and no Docker files.
- Never commit secrets, keys, keystores, personal names, e-mail addresses or paths below a home folder: the repository
  is public. `make secret-scan` looks for them.
- Never push. Pushing to `main` is the owner's decision.
- Do not change git hooks or git configuration.
- Hosted CI never runs a torrent or debrid test, or any test suite; see [docs/ci.md](docs/ci.md) before touching
  `.github/`.

## Commands

| Command | What it does |
| --- | --- |
| `make setup` | resolves dependencies with the pinned toolchain |
| `make check` | the full gate: format, analyze, test, bdd, trace; one `PASS` or `FAIL` line each |
| `make check-docs` | the short gate for a change that touches only `README.md` and Markdown under `docs/` |
| `make trace` | every spec scenario has a feature scenario |
| `make landing-shots` | renews the landing page's pictures after a change to a screen it shows (macOS); look at them afterwards |
| `make help` | every other target |

Use `fvm dart` and `fvm flutter`, never a bare `dart` or `flutter`. Run any long command in the background and read
its log afterwards; do not wait on it in the foreground.

## The one final gate

Run exactly one full `make check`, after merging `main` into your branch and before you finish. Do not run a baseline
gate before you start. A run can wait in a queue for a free slot: that is normal, do not cancel or work around it.

- **Gates fail.** If the final `make check` fails in a file you touched, the task is not done: fix it, or log the
  failing gate in your report and do not complete the task.
- **Failure outside the touched files.** If it fails in a test in a file you did not touch, rerun that test file
  alone. When it passes alone the gate counts as green; report both results. If it fails alone too, check whether it
  also fails on `main` and report that as a failure on `main` instead of fixing it.
- **Documentation-only change.** If your change touches only `README.md` and Markdown under `docs/`, run
  `make check-docs` in place of `make check`. It refuses any other change (exit 2) and lists the files; then run the
  full gate. Never move or hide a file to make it accept.
- **Security-critical task.** A task tagged security, and any change to guardrail files (hooks, workflows, `Makefile`,
  `CODEOWNERS`, gate scripts), goes to review and not to done. It is completed only after a reviewer agent on the opus
  tier or a human approves.

## Report format

Report once, in at most 150 words: the branch and commit to merge, what you built, the scenarios turned green or
still deferred (with task ids), the totals line of the gate, judgement calls where the spec was silent, and anything
that needs a new task or that you could not do. Say plainly what failed.

## Brief template

An agent is briefed with a pointer to this guide plus its task, never with a copy of the guide. The brief is this
template with the four fields filled in:

<!-- brief-template:start -->
```text
Task {{TASK_ID}} (model tier {{MODEL_TIER}}).
Board file: {{BOARD_FILE}}. Your board id is {{AGENT_ID}}.
Read {{GUIDE_PATH}} completely, then do the task as written in its tasks.md.
```
<!-- brief-template:end -->

For example, task LIB-104 on the sonnet tier gets its id, `golpo.board.md`, `sonnet` and `AGENTS.md` in those places.
Add task-specific facts (a schema version, a forbidden file) after those lines; do not restate rules from this guide.
