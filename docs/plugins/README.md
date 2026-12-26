---
title: Plugin author docs
targets: "1.2"
---

# Golpo plugin docs

These pages explain how to write, test, sign and publish a Golpo plugin with the plugin SDK in `packages/plugin_sdk/`.

The pages are plain Markdown. Read them on the documentation site at `https://nafiulis.me/golpo/`, in the repository, or build them to static HTML with `npm run docs:build` in `packages/plugin_sdk/`.

Every page targets host API 1.1. The `targets` field in each page's front matter names the API version the page documents.

## Pages

- Getting started: [guides/getting-started.md](guides/getting-started.md), a first search plugin from an empty folder to an installed package
- Capability guides: [guides/search.md](guides/search.md), [guides/source.md](guides/source.md), [guides/account.md](guides/account.md), [guides/metadata.md](guides/metadata.md), [guides/progress-sync.md](guides/progress-sync.md), [guides/texts.md](guides/texts.md)
- Combined capabilities: [guides/combined.md](guides/combined.md), a store-style plugin that uses several capabilities together
- Security and sandbox: [guides/security.md](guides/security.md)
- Publishing: [guides/publishing.md](guides/publishing.md)
- Troubleshooting: [guides/troubleshooting.md](guides/troubleshooting.md)
- Skill for AI agents: the `golpo-plugin` skill, `packages/plugin_sdk/skills/golpo-plugin/SKILL.md`, a short path through these pages for an agent that writes a plugin. `golpo-plugin init` copies it into a new project's `.claude/skills/` and `.agents/skills/`
- Glossary: [guides/glossary.md](guides/glossary.md)
- Reference (generated from the SDK types and schemas): [reference/manifest.md](reference/manifest.md), [reference/host-api.md](reference/host-api.md), [reference/entry-points.md](reference/entry-points.md), [reference/errors.md](reference/errors.md), [reference/limits.md](reference/limits.md)

Complete example plugins live in `examples/`. Guides include their code from there instead of copying it.

## Conventions

Read [STYLE.md](STYLE.md) before you write a page. It sets the writing rules and how code samples are marked.

## Licence

The pages and the SDK are MIT licensed: see [LICENSE.md](LICENSE.md).

## Checking the samples

Every `ts` or `js` code block in these pages has a mark: `run`, `typecheck` or `illustrative`. Run `npm run test:docs` in `packages/plugin_sdk/` to compile the samples against the SDK types and run the `run` samples on the harness. A block with no mark fails. STYLE.md lists the marks and their attributes.
