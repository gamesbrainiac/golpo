---
title: Plugin author docs
targets: "1.2"
---

# Golpo plugin docs

These pages explain how to write, test, sign and publish a plugin for the Golpo audiobook app. You write a plugin with the plugin SDK, the npm package `@golpoaudio/plugin-sdk`.

**The SDK is not on npm yet.** Until the first release you build the package file from the [Golpo repository](https://github.com/gamesbrainiac/golpo). [Getting started](guides/getting-started.md) shows how.

Read these pages on the documentation site, `https://nafiulis.me/golpo/`. The SDK package also holds a copy: `golpo-plugin docs` prints where it is.

Every page targets host API 1.2. The `targets` field in each page's front matter names the API version the page documents. [API version compatibility](guides/publishing.md#api-version-compatibility) says which versions of the app run your plugin, and where users can install it.

## Pages

- Getting started: [guides/getting-started.md](guides/getting-started.md), a first search plugin from an empty folder to an installed package
- Capability guides: [guides/search.md](guides/search.md), [guides/source.md](guides/source.md), [guides/account.md](guides/account.md), [guides/metadata.md](guides/metadata.md), [guides/progress-sync.md](guides/progress-sync.md), [guides/texts.md](guides/texts.md)
- Combined capabilities: [guides/combined.md](guides/combined.md), a store-style plugin that uses several capabilities together
- Security and sandbox: [guides/security.md](guides/security.md)
- Publishing: [guides/publishing.md](guides/publishing.md)
- Troubleshooting: [guides/troubleshooting.md](guides/troubleshooting.md)
- Skill for AI agents: the `golpo-plugin` skill, a short path through these pages for an agent that writes a plugin. `golpo-plugin init` copies it into a new project's `.claude/skills/` and `.agents/skills/`
- Glossary: [guides/glossary.md](guides/glossary.md)
- Reference (generated from the SDK types and schemas): [reference/manifest.md](reference/manifest.md), [reference/host-api.md](reference/host-api.md), [reference/entry-points.md](reference/entry-points.md), [reference/errors.md](reference/errors.md), [reference/limits.md](reference/limits.md)

The guides show complete example plugins. Their projects, with tests and fixtures, are in `docs/plugins/examples/` in the repository.

## Licence

The pages and the SDK are MIT licensed: see [LICENSE.md](LICENSE.md).

## Changing these pages

You need this section only to change the documentation itself, in the repository. Read [STYLE.md](STYLE.md) first. It sets the writing rules and how code samples are marked.

Every `ts` or `js` code block in these pages has a mark: `run`, `typecheck` or `illustrative`. Run `npm run test:docs` in `packages/plugin_sdk/` to compile the samples against the SDK types and run the `run` samples on the harness. A block with no mark fails. STYLE.md lists the marks and their attributes.
