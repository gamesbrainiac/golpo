# Audnexus plugin (`org.golpo.audnexus`)

Fills in the details of audiobooks that the user has: narrators, series and number, length, description, publisher,
release date, language and cover. The source is [Audnexus](https://github.com/laxamentumtech/audnexus), an open-source
service run by volunteers at `api.audnex.us`, with data from Audible's catalogue. The plugin has only the `metadata`
capability (`lookupMetadata`): no account, no search, no downloads, no purchases.

**It is not offered in the app.** It is in neither edition and not in `tools/bundle-plugins.sh`; it is installed from a
file or link (decision D8 of `openspec/changes/complete-book-details/design.md`).

## What it does

- **Search.** One request with title and first author. Only when that finds nothing it sends a second one: without an
  edition note such as "(Unabridged)" and without the subtitle, or, if there is neither, without the author. Nothing
  else leaves the device. The service has no lookup by ISBN and its API description does not say that its search takes one, so a
  known ISBN or ASIN is only compared with the answer.
- **Confidence.** 1 for the record with the ISBN or ASIN of the query. Otherwise 0.95 × (0.7 × title similarity +
  0.3 × author agreement), so a match by text never reaches 1.
- **Order.** Many editions of one title have the same confidence, and the first hit of the service is often the wrong
  one: for "Dracula" it was a new dramatisation. Every candidate carries its length (`durationSeconds`) when the
  service knows it, and the host chooses by it. Among equal matches, those with a length come first, then whole
  readings before abridgements and adaptations.
- **Fields.** Texts leave the plugin as plain text. A series position that is no single number ("1-3") is left out, and
  so are people with only a role ("A. Person - translator") among the authors. Ratings, ASINs of people and genres are
  dropped before anything is stored. The cover is an address on `m.media-amazon.com`; the plugin never requests it.
  A candidate has no field for an ISBN, so the record's ISBN is not returned.
- **Load on the service.** Answers are kept for 24 hours, as the service allows. At most 2 requests per lookup and 60 a
  minute. After a 429 nothing is asked until the time in `Retry-After` is over: a lookup that needs a request then fails
  with `rate-limited` and the seconds that are left. Cached answers are still given.
- **Region.** The setting "Catalogue region" chooses the catalogue; the default is the United States.

## Layout

- `src/index.ts`: the entry point. `src/lookup.ts`: search texts, order, candidates. `src/match.ts`: confidence.
  `src/record.ts`, `src/plain-text.ts`, `src/isbn.ts`: reading one record. `src/client.ts`: requests, cache, limits.
- `src/golpo-grants.d.ts`: the grants of `manifest.json` for the types.
- `fixtures/`: recorded and invented answers (see its README). `test/`: the tests, which never use the network.
- `icon.svg`: an original drawing, not the logo of Audnexus.

## Commands

Run them in this folder. After `npm ci` none of them needs the network.

```sh
npm --prefix ../../packages/plugin_sdk ci   # builds the SDK
npm ci
npm run validate
npm run build                               # writes plugin.js and its hash in manifest.json
npm test                                    # the tests, then the conformance suite
```

To try it on a device, make a TEST ONLY key once and sign with it. The key and the package are ignored by git. Such a
package is shown as unverified in the app.

```sh
mkdir -p .dev-keys && npx golpo-plugin keygen --out .dev-keys/test-only.key
npm run build
npx golpo-plugin pack --sign --key .dev-keys/test-only.key
```
