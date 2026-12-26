---
title: Writing style
targets: "1.2"
---

# Writing style

This page is for people who change this documentation in the Golpo repository. You do not need it to write a plugin.

These rules apply to every page in `docs/plugins/`.

## Sentences and paragraphs

- Keep sentences under 25 words. Split longer sentences.
- Use active voice. Write "The host shows the confirmation", not "The confirmation is shown by the host".
- Put one idea in each paragraph.
- Address the reader as "you".
- Use plain words. Write "use", not "utilize".

## Terms

- Use one term for each concept, and always the same one. The terms of art are: plugin, capability, manifest, descriptor, host API, sandbox, trust level, entry point, credit and content key.
- Do not swap in a synonym for a term of art.
- Write code names exactly as the code writes them, in backticks: `definePlugin`, `host.fetch`, `manifest.json`.

## Headings

- Use sentence case.
- Start each page with one `#` heading.
- Use `##` for sections and `###` for subsections. Do not skip a level.

## Code samples

Every fenced block in a `ts` or `js` language (also written `typescript` or `javascript`) needs a mark after the language. A block with no mark fails the docs check. Other languages (`json`, `sh`, `text`, `md`) need no mark.

- `ts run` compiles the code against the SDK types and runs it on the SDK harness. The page states the call and the result.
- `ts typecheck` compiles the code against the SDK types and does not run it.
- `ts illustrative` is an excerpt for explanation. It is never compiled. Use it rarely. It must not contain plugin code: no `definePlugin`, no SDK import, no `host.` call and no `export`. Mark such code `typecheck` instead.
- Shell commands use the mark `sh run`. Put the output a command should print in a following `text output` block. The tutorial check runs these blocks.

  `npm run test:tutorial` in `packages/plugin_sdk/` runs the `sh run` blocks of `guides/getting-started.md` in order, in a clean temporary folder, offline. Each line of a block is one command, and `cd <directory>` changes the folder for the next lines. The `text output` block must come directly after its `sh run` block and holds stdout and stderr together. A step with no `text output` block must print nothing. The check compares line by line after it shows the folder as `<work>` and removes white space at the end of each line. A line may hold `{{name}}` for a value that differs on each run, such as a key id; it matches any text at that place. A command with a non-zero exit code, or output that differs, fails the check and names the step.

Run `npm run test:docs` in `packages/plugin_sdk/` to check every sample. Name a page to check only that page, for example `npm run test:docs -- guides/search`. Add `--verbose` to list the samples that pass. A problem prints as `<page>:<line>: <message>`.

### Attributes

Attributes follow the mark as `key=value`. Write a value that has spaces in double quotes. An unknown attribute is an error. A `ts illustrative` block takes none.

- `capabilities=search,source` names the capabilities of the sample's manifest.
- `network=books.example.org,*.example.net` names the hosts the manifest may reach. Without it `host.fetch` does not exist, as for a plugin with no network permission.
- `secureStorage=true` grants `host.secureStorage`.
- `manifest=../examples/search/manifest.json` takes all three from a manifest file instead. Do not combine it with the three above.
- `preamble=_context.ts` puts the code of a hidden file before the sample. Use it when a fragment needs a declaration to compile. Lines in the page still match: an error is reported at the line of the sample.
- `entry=search` (run only) names the entry point the page calls. It is required.
- `fixtures=../fixtures/search` (run only) names a folder of `host.fetch` answers. Paths are relative to the page and stay inside the repository. The network is never used: a request with no fixture fails the sample.

Each sample compiles as its own module, with strict settings and only the ES2022 library. The `@golpoaudio/plugin-sdk` imports resolve to the SDK's types.

### How a run sample states its call and result

Put these blocks right after the sample, with nothing between them:

- `json input` holds the arguments of the call as a JSON array. Leave it out for a call with no arguments.
- `json output` holds the result the call must return.
- `json error` holds `{ "code": "...", "reason": "..." }` when the call must fail with that error. The reason is optional. A plugin that throws something other than a `host.PluginError` fails with code `plugin-fault` and reason `exception`.

Write one of `json output` and `json error`. A run sample without either fails.

This is a complete example. It shows the blocks in a `text` fence so that the check does not run them:

````text
```ts run entry=add
export function add(a: number, b: number): number {
  return a + b;
}
```

```json input
[2, 3]
```

```json output
5
```
````

An included code file takes its mark from the directive. Write the mark and its attributes after the path:

```text
<!-- include: ../examples/search/src/index.ts typecheck -->
```

The words after the path are the mark and attributes of the block the build makes. A problem in an included file is reported at the include line, followed by the file and line in square brackets.

## Including code

Do not copy code into a page. Include the file instead, with a directive on its own line. The path is relative to the page:

```md illustrative
<!-- include: ../examples/search/src/index.ts -->
```

The build puts an included code file into a fenced code block. It uses the file's extension as the language. An included Markdown file is inserted as Markdown. A Markdown file whose name starts with `_` is a fragment, not a page. A missing file, a path outside the repository and an include cycle fail the build.

## Links and images

- Link to another page with a relative path that ends in `.md`, such as `guides/search.md`.
- Do not link to other files in the repository. The built HTML contains only the docs pages.
- Write for a reader outside the project. Do not name tickets, internal decisions or planning documents. `npm run check:docs-public` fails on them.
- Give every image a text alternative. Put images in `docs/plugins/`.

## Plain Markdown

- A page must read well on GitHub. Keep the text clear even without the built HTML.
- Do not write HTML tags. The build shows them as text.
- Do not use strikethrough. The build refuses it.

## Troubleshooting entries

`guides/troubleshooting.md` has one entry for each error code of `reference/errors.md`: the run-time codes and the validation codes. An entry is a heading of level `##` to `######` that contains the code in backticks, such as ``### `manifest.missing-field` ``. Give each entry the fix. A code in running text, in a table or in a code block is not an entry. An entry for a code that no longer exists is an error too.

Run `npm run check:docs-troubleshooting` in `packages/plugin_sdk/` to check it. It names each missing code and each stale entry. While the guide does not exist the check passes with a notice. Add `--require` to make a missing guide an error.

## Checked rules

Run `npm run lint:docs-style` in `packages/plugin_sdk/` to check the prose rules. The lint prints `<page>:<line>: <rule>: <message>` for each problem and exits 1. Add `-- --docs <folder>` to check another folder.

- `sentence-length`: a prose sentence has more than 25 words. A code span counts as one word. Each list item is its own text. Code blocks, tables, headings and front matter are not checked.
- `heading-case`: a heading is in sentence case. Only the first word, code spans and acronyms may start with a capital. So may these names: Golpo, LibriVox, Open Library, GitHub, Markdown, JSON, HTTPS, SDK, API, CLI, FAQ, PKCE and OAuth.
- `heading-levels`: a page has one `#` heading, and no heading skips a level.
- `glossary-first-use`: on each page under `guides/`, the first use of each term of art in prose is a link to the glossary, such as `glossary.md#host-api`. Uses in headings, code and tables do not count.

The generated pages under `reference/` are not checked by `sentence-length`, `heading-case` or `heading-levels`. Their sentences do not pass the length rule, and the SDK generates them. Fix the generator or the types instead of editing the pages.
