# Proposal

## Why

Golpo is an empty repository. Before any feature can be built by parallel agents we need a reproducible toolchain, an app shell that runs on iOS and Android, a BDD harness that turns spec scenarios into executable tests, and guardrails that stop bad changes locally and in CI.

## What Changes

- Create the Flutter monorepo layout (`app/`, `packages/golpo_core/`, `features/`, `tools/`) with a single `make` entry point.
- Provide a podman dev container with the pinned Flutter and Android toolchain, so every agent and CI job builds with the same versions.
- Ship an app shell: four bottom tabs (Library, Search, Downloads, Settings), the ink + amber theme with a light variant, empty states, and accessibility baselines.
- Set up the BDD harness: Gherkin feature files under `features/`, generated widget tests, and a traceability check between OpenSpec scenarios and feature scenarios.
- Add quality gates: git hooks (format, analyze, tests, secret scan, commit message), and a CircleCI pipeline that reruns them natively on Linux, enforces coverage, audits dependencies, builds Android on Linux and iOS on CircleCI's macOS executor.
- Define the agent workflow: the boardy board as task source of truth, a sync from `tasks.md` to the board, per-task model routing, and a Jev helper that agents use for cheap typed judgments instead of spending LLM tokens.

Out of scope: any library, playback, plugin, search or download behaviour; store release signing and publishing; CarPlay, Android Auto, watch and widgets.

## Capabilities

### New Capabilities
- `dev-environment`: reproducible local and containerised toolchain and the single command surface used by people, agents and CI.
- `app-shell`: application launch, primary navigation, theming and baseline accessibility.
- `bdd-traceability`: executable Gherkin features and the link between spec scenarios and tests.
- `quality-gates`: local hooks and CI pipeline checks that every change must pass, and protection of the guardrails themselves.
- `agent-workflow`: how tasks reach agents, how models are chosen, and how agents keep token use low.

### Modified Capabilities

None.

## Impact

- New: `app/`, `packages/golpo_core/`, `features/`, `tools/`, `Makefile`, `Containerfile`, `lefthook.yml`, `.circleci/config.yml`, `CODEOWNERS`, `AGENTS.md`.
- New dependencies: Flutter SDK (pinned), Android SDK, podman, lefthook, gitleaks, Node (for tools), the TypeSafe SDK (Jev).
- Requires the private GitHub repository `golpo` on the Free plan (no branch protection or environment approvals; guardrails are checks and conventions) with CircleCI connected (including a macOS executor for iOS builds on main and iOS-relevant pull requests); requires `TYPESAFE_API_KEY` for the Jev helper (helper degrades to a documented fallback without it).
