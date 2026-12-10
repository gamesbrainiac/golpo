# Open Library fixtures

Recorded and synthetic HTTP answers that the offline tests replay through the SDK's mock `host.fetch`
(`MockHost`). Each `*.json` file uses the SDK fixture format (`format: 1`, `fixtures: [{ request, response | failure }]`).
Fixtures answer by request URL: the first unused match answers, and the last one repeats. Matching is by the query
as a set, but the URLs below are the exact shape the plugin sends.

## Request URL contract (for REF-303 to REF-306)

| Purpose | Request URL |
| --- | --- |
| ISBN edition (hyphens removed, 13 or 10 digits) | `https://openlibrary.org/isbn/<isbn>.json` |
| The edition's work, for the description | `https://openlibrary.org<works key>.json`, for example `https://openlibrary.org/works/OL85892W.json` |
| Title and author search | `https://openlibrary.org/search.json?title=<title>&author=<first author>&limit=10&fields=key,title,author_name,first_publish_year,cover_i,language,publisher,isbn` |
| Cover (built, never fetched by the plugin) | `https://covers.openlibrary.org/b/id/<cover_i>-L.jpg` |

Decisions the design left open:

- **Search fields.** The `fields` list is the one the recorded requests carry (listed above): it is what the
  plugin reads from each search document. The title and author are percent-encoded by hand, spaces as `%20`.
- **The ISBN lookup redirects.** `/isbn/<isbn>.json` answers `302` with a `Location` on `/books/OL…M.json`
  (`text/html` content type). The plugin receives the edition at the end of the redirect. The edition's `works`
  key names the work record, which carries the description.
- **Author names are not in the edition.** Real editions and works give authors as `/authors/OL…A` keys only, so the
  names would need one more request (a lookup may send at most 2). The plugin must take the names from its own
  input or leave them out; see the report of REF-302.
- **Language codes** in search documents are three-letter ISO 639-2 codes (`eng`, `fre`, `gle`, `chi`), not
  two-letter tags; editions give `languages: [{ key: "/languages/eng" }]`.
- **Cover ids**: `cover_i` in search documents and `covers` in editions and works. An edition's `covers` may
  contain `-1`, which means no cover.

## Fixture files

Recorded means captured through the SDK record mode (`MockFetch` with `record`) on 2026-12-10, then trimmed.
Synthetic means written by hand in the API's documented shape, with no real record behind it.

| File | LOOKUPS entry | Request URL | Source |
| --- | --- | --- | --- |
| `isbn-edition.json` | `isbnMatch` (978-0-14-143984-6) | `https://openlibrary.org/isbn/9780141439846.json` | recorded: 302 to the edition, `Location` `https://openlibrary.org/books/OL10416488M.json` |
| `isbn-edition.json` | `isbnMatch` (hop target) | `https://openlibrary.org/books/OL10416488M.json` | recorded, trimmed to title, authors, publish_date, publishers, languages, covers, works, isbn_13, key |
| `work.json` | `isbnMatch` (work record) | `https://openlibrary.org/works/OL85892W.json` | recorded, trimmed to key, title, description (an object), covers (first 10), authors |
| `text-search.json` | `ranked`, `badChecksum`, `"same input twice"`, privacy | `https://openlibrary.org/search.json?title=Dracula&author=Bram%20Stoker&limit=10&fields=…` | recorded (`numFound` 192), trimmed to 10 docs; publishers cut to 3 and isbn lists to 2 per doc; `language` kept, including missing ones |
| `empty-search.json` | `noResults` (`zzz-no-such-book`, `Nobody Atall`) | `…search.json?title=zzz-no-such-book&author=Nobody%20Atall&limit=10&fields=…` | recorded: real empty answer (`numFound` 0, `docs` []) |
| `synthetic-isbn.json` | `descriptionObject` (978000000001 with check digit) | `https://openlibrary.org/isbn/9780000000019.json` and `https://openlibrary.org/works/OL99990001W.json` | synthetic: the edition and the work (description `{ type, value }` with the CASES text); the synthetic ISBN has no real record |
| `synthetic-search.json` | `sparse` (`Synthetic Sparse Record`) | `…search.json?title=Synthetic%20Sparse%20Record&author=Test%20Author&…` | synthetic: one doc, no publisher, no language, no cover |
| `synthetic-search.json` | `withCover` (`Synthetic Cover Record`) | `…search.json?title=Synthetic%20Cover%20Record&author=Test%20Author&…` | synthetic: one doc with `cover_i` 8739161 |
| `synthetic-search.json` | `noCover` (`Synthetic No Cover Record`) | `…search.json?title=Synthetic%20No%20Cover%20Record&author=Test%20Author&…` | synthetic: one doc with neither `cover_i` nor `isbn` |
| `synthetic-search.json` | `weakMatch` (`Synthetic Weak Match`, `Unknown Writer`) | `…search.json?title=Synthetic%20Weak%20Match&author=Unknown%20Writer&…` | synthetic: one doc with an unrelated title and author (below the host threshold) |
| `synthetic-errors.json` | `rateLimited` (`Synthetic Rate Limited 120`) | `…search.json?title=Synthetic%20Rate%20Limited%20120&author=Test%20Author&…` | synthetic: 429 with `retry-after: 120` |
| `synthetic-errors.json` | `serverError` (`Synthetic Server Error`) | `…search.json?title=Synthetic%20Server%20Error&author=Test%20Author&…` | synthetic: 503 |
| `synthetic-errors.json` | `uncachedOffline` (`Synthetic Uncached Offline`) | `…search.json?title=Synthetic%20Uncached%20Offline&author=Test%20Author&…` | synthetic: `offline` failure |
| `synthetic-cached.json` | `cached` (`Synthetic Cached Lookup`) | `…search.json?title=Synthetic%20Cached%20Lookup&author=Test%20Author&…` | synthetic: a 200 with one doc, then an `offline` failure for the same request (the cached lookup) |

`…` stands for `https://openlibrary.org/` and `&limit=10&fields=key,title,author_name,first_publish_year,cover_i,language,publisher,isbn`.

### Recording run

Five real GET requests went to `openlibrary.org` (the ISBN lookup and its 302 hop, the edition it redirects to,
the work record, the Dracula search and the empty search). None went to `covers.openlibrary.org`, and no cookies,
tokens or other identifying data were sent: the record mode's default `User-Agent` names only the plugin id and
the app version. Each request was followed by a pause of at least 2.5 seconds.

Response headers are trimmed to `content-type`, `location` (the redirect) and `retry-after` (the 429). Every other
server header was dropped.

## Re-recording

The record run needs network access to `openlibrary.org` only. Use the SDK's record mode with a `MockFetch` whose
`record` option is set and whose fixtures directory is a scratch directory (the run writes one file per hop, named by
a hash), then trim the bodies as described above:

```
const mock = new MockFetch({ allowlist: ['openlibrary.org'], pluginId: 'org.golpo.openlibrary', appVersion: '1.0.0',
  fixturesDir: '<scratch dir>', record: { transport: vettedTransport(), env: {}, onEvent } });
await mock.fetch([url, { method: 'GET' }]);
```

Keep the traffic polite: plain GET only, at least 2 seconds between requests, and no retry loop. The synthetic
entries are written by hand and are not re-recorded. The fixtures are checked by
`packages/plugin_sdk/test/open-library-plugin.test.ts`, which fails on a secret name, a non-HTTPS or
non-allowlisted URL, a missing lookup, or a file over 50 KB.
