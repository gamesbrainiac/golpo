# Project Gutenberg

`org.golpo.gutenberg`, a first-party `texts` plugin that demonstrates how a texts plugin is built (design D13 of
`add-companion-texts`). It is not a plugin for real use: its catalogue will be a frozen copy of Gutenberg's catalogue file,
taken once, and its User-Agent contact is a placeholder (`src/contact.ts`).

Until the catalogue and the search and download entry points are built, `searchTexts` and `getTextDownload` reject with
`not-entitled` reason `not-found`.

## Commands

Run them in this directory after `npm ci`. None of them needs the network.

| Command | What it does |
| --- | --- |
| `npm run validate` | checks `manifest.json` with the rules of the Golpo app |
| `npm run build` | bundles `src/index.ts` into `plugin.js` and writes its hash to `manifest.json` |
| `npm test` | runs the vitest suite in `test/` in the SDK's mock host |
| `npm run pack` | writes a `.golpo` package |
