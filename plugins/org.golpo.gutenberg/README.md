# Project Gutenberg

`org.golpo.gutenberg` is a first-party `texts` plugin. It is a demonstration (design D13 of `add-companion-texts`).

## What the plugin is

This plugin is an example. It shows how a texts plugin searches a catalogue, offers downloads and is bundled with the app. Development builds of Golpo have it; no finished version does (see the rule below).

## The frozen catalogue

The catalogue is a frozen copy of Project Gutenberg's catalogue file. It was downloaded exactly once, on 2026-12-16 (`plugins/org.golpo.gutenberg/catalogue/provenance.json`, fields `catalogueDate` and `downloadedAt`). It is never refreshed. The generator (`plugins/org.golpo.gutenberg/scripts/build-catalogue.mjs`) refuses to run again when `catalogue/provenance.json` exists. Do not run it again.

## The cut and the size

Figures from `plugins/org.golpo.gutenberg/catalogue/provenance.json`:

- Rows read: 79,769.
- Titles kept: 28,992 (`rows.kept`).
- Languages: 7 (`en`, `fr`, `de`, `es`, `it`, `nl`, `pt`), with `en` holding 23,283 titles (`rows.keptPerLanguage`).
- Titles dropped: 43,575 over the size budget, 5,951 in an unsupported language, and 1,251 that are not text (`rows.dropped`).
- Index size: 1,883,328 bytes (`index.bytes`). The index module is 1,999,996 bytes against a budget of 2,000,000 bytes (`index.moduleBytes`, `index.budgetBytes`).

Limits from `plugins/org.golpo.gutenberg/test/size.test.ts`:

- The bundle is at most 2,300,000 bytes (`MAX_BUNDLE_BYTES`).
- The whole package (manifest, bundle, icon and a 4,096-byte signature allowance) is at most 2.5 MiB uncompressed (`MAX_PACKAGE_BYTES`). The host's package limit is 5 MiB.

## Provenance

`plugins/org.golpo.gutenberg/catalogue/provenance.json` records:

- The generator version (`generatorVersion`: 1), the catalogue date and the download time.
- The source URL (`https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv`), the HTTP status (200), the file name, its size in bytes and its SHA-256.
- How many rows were read, kept and dropped, and why, with the count per kept language.
- The SHA-256 and size of the index, and the SHA-256 and size of the index module, with the budget.

## Downloads

Downloads use only `www.gutenberg.org`. The URL patterns come from `plugins/org.golpo.gutenberg/FILE-HOSTS.md`:

- EPUB with images: `https://www.gutenberg.org/ebooks/<id>.epub3.images`.
- EPUB without images: `https://www.gutenberg.org/ebooks/<id>.epub.noimages`.
- Kindle: `https://www.gutenberg.org/ebooks/<id>.kindle.images`.
- Plain text, UTF-8: `https://www.gutenberg.org/ebooks/<id>.txt.utf-8`.

The download descriptor carries no file size, checksum or content key. `getTextDownload` in `src/download.ts` builds it from the frozen index only.

## Never in a finished version

The owner decided on 2026-12-27 that no finished version of Golpo, of either edition, has this plugin. The rule is the list `neverReleasedPluginIds` in `packages/golpo_plugin_host/lib/src/install/never_released.dart`. It does not depend on the contact, on `POLICY.md` or on a signing key:

- `tools/bundle-plugins.sh --release` leaves the plugin out, and refuses it when it is asked for.
- `make sign-first-party` never signs it.
- A release build of the app has the folder `app/release_plugins` in the place of `app/assets/plugins`; the check of the committed plugins refuses the plugin there.
- `make guard-flavours` and the release commands fail when a finished app holds a file `org.golpo.gutenberg.golpo`.
- A release build of the app ignores the package even if it were there.

## The contact

The contact in the User-Agent is in `plugins/org.golpo.gutenberg/src/contact.ts`. It is a placeholder. `tools/guardrails/gutenberg-contact.sh` refuses an email address and anything else that is not a plain `https` web address.

## Running the tests offline

Run these in this directory after `npm ci`:

```
npm test
```

`npm test` runs the vitest suite in `test/` in the SDK's mock host. It needs no network.

Other commands:

| Command | What it does |
| --- | --- |
| `npm run validate` | checks `manifest.json` with the rules of the Golpo app |
| `npm run build` | bundles `src/index.ts` into `plugin.js` and writes its hash to `manifest.json` |
| `npm run pack` | writes a `.golpo` package |
