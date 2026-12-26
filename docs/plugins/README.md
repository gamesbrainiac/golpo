---
title: Plugin author docs
targets: "1.2"
---

# Golpo plugin docs

A plugin teaches the Golpo audiobook app a new trick: where to look for books, how to fetch them, or what to say about them. You write it in TypeScript or JavaScript. These pages take you from an empty folder to a signed package.

New here? Read [Getting started](guides/getting-started.md). It builds a small search plugin step by step.

**The SDK is not on npm yet.** Its package will be `@golpoaudio/plugin-sdk`. Until the first release you build it from the [Golpo repository](https://github.com/gamesbrainiac/golpo), and Getting started shows how.

## What a plugin can do

- [Search](guides/search.md): find titles and show them in the app
- [Source](guides/source.md): hand the app the files of a title to download
- [Account](guides/account.md): let the user sign in to a service
- [Metadata](guides/metadata.md): fill in covers, authors and descriptions
- [Texts](guides/texts.md): offer the text of a book to read along
- [Progress sync](guides/progress-sync.md): planned, the app does not use it yet
- [Combined capabilities](guides/combined.md): one store-style plugin that does several of these

## Before you publish

- [Security, privacy and sandbox](guides/security.md): what your code can reach and what it cannot
- [Publishing a plugin](guides/publishing.md): signing, packaging and updates
- [API version compatibility](guides/publishing.md#api-version-compatibility): which versions of the app run your plugin, and where users can install it
- [Troubleshooting](guides/troubleshooting.md): what an error means and how to fix it

## Look something up

- [Manifest](reference/manifest.md), [host API](reference/host-api.md) and [entry points](reference/entry-points.md)
- [Error codes](reference/errors.md) and [limits, permissions and trust levels](reference/limits.md)
- [Glossary](guides/glossary.md)

## More ways to read this

These pages are at `https://nafiulis.me/golpo/`, and the SDK package holds a copy: `golpo-plugin docs` prints where it is. If an AI agent writes your plugin, `golpo-plugin init` adds the `golpo-plugin` skill to your project, a short path through these pages. Every page targets host API 1.2.

The guides show complete example plugins. Their projects, with tests and fixtures, are in `docs/plugins/examples/` in the repository.

## Licence

The pages and the SDK are MIT licensed: see [LICENSE.md](LICENSE.md).

## Changing these pages

You need this section only to change the documentation itself, in the repository. Read [STYLE.md](STYLE.md) first. It sets the writing rules and how code samples are marked.

Every `ts` or `js` code block in these pages has a mark: `run`, `typecheck` or `illustrative`. Run `npm run test:docs` in `packages/plugin_sdk/` to compile the samples against the SDK types and run the `run` samples on the harness. A block with no mark fails. STYLE.md lists the marks and their attributes.
