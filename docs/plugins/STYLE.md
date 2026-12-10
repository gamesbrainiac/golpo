---
title: Writing style
targets: "1.0"
---

# Writing style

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

- Mark every fenced block with a word after its language: `ts run`, `ts typecheck` or `ts illustrative`.
- `run` marks code or commands that run in CI on the SDK harness.
- `typecheck` marks code that compiles against the SDK types but does not run.
- `illustrative` marks an excerpt for explanation only. It is never compiled. It must not contain plugin code.
- Shell commands use the mark `sh run`. Put the output a command should print in a following `text output` block.

## Including code

Do not copy code into a page. Include the file instead, with a directive on its own line. The path is relative to the page:

```md illustrative
<!-- include: ../examples/search/src/index.ts -->
```

The build puts an included code file into a fenced code block. It uses the file's extension as the language. An included Markdown file is inserted as Markdown. A Markdown file whose name starts with `_` is a fragment, not a page. A missing file, a path outside the repository and an include cycle fail the build.

## Links and images

- Link to another page with a relative path that ends in `.md`, such as `guides/search.md`.
- Do not link to other files in the repository. The built HTML contains only the docs pages.
- Give every image a text alternative. Put images in `docs/plugins/`.

## Plain Markdown

- A page must read well on GitHub. Keep the text clear even without the built HTML.
- Do not write HTML tags. The build shows them as text.
- Do not use strikethrough. The build refuses it.
