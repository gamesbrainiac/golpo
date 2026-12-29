# LibriVox fixtures

Recorded HTTP answers that the offline tests replay through the SDK's mock `host.fetch` (`MockHost`).
Each `*.json` file uses the SDK fixture format (`format: 1`, `fixtures: [{ request, response | failure }]`).
Fixtures answer by request URL; the first unused match answers and the last repeats. Matching is by the
query as a set, so parameter order does not matter, but the URLs below are the exact shape the plugin sends.

## Request URL contract (for REF-204 to REF-207)

| Purpose | Request URL |
| --- | --- |
| Search by title | `https://librivox.org/api/feed/audiobooks?format=json&extended=1&limit=20&title=<title>` |
| Search by author | `https://librivox.org/api/feed/audiobooks?format=json&extended=1&limit=20&author=<surname>` |
| Next page | the search URL with `&offset=<n>` added (`n` is encoded in the opaque `nextPage`) |
| Details, and the lookup a download needs | `https://librivox.org/api/feed/audiobooks?format=json&extended=1&id=<id>` |
| Archive metadata for a download | `https://archive.org/metadata/<identifier>` (`identifier` is the last path part of the record's `url_iarchive`) |
| Audio file (redirect hop) | `https://archive.org/download/<identifier>/<file>` |

Decisions the design left open:

- **Author queries send the surname.** The catalogue answers `author=Bram Stoker` with not-found (recorded,
  `author=Bram%20Stoker`) and `author=Stoker` with 15 real hits. The plugin therefore sends the last word of
  the author text as `author`. The `author=Bram%20Stoker` fixture stays so a plugin that sends the full name
  gets the recorded answer.
- **Parameter order** is `format`, `extended`, `limit`, then `title`, `author`, `id` or `offset`.
- **No trailing slash** on the catalogue path (the recorded requests did not need one).
- Page size is `limit=20`. The `dracula` search has one real hit, so no real second page exists; the
  `offset=20` fixture is the real not-found answer. The two-page scenario therefore uses the synthetic
  `synthetic-paged` query (`paged.json`).
- **Title then author** (REF-204): a text-only query of several words that finds no title is asked once more as
  an author (`author=<last word>`), so "Bram Stoker" typed as text finds the books. A single word is not
  retried. A call sends at most 2 requests.

## Fixture files

Recorded means captured through the SDK record mode on 2026-12-10 and then trimmed. Synthetic means
written by hand from the API's documented shapes.

| File | CASES entry | Request URL | Source |
| --- | --- | --- | --- |
| `search.json` | `titleQuery` (`dracula`) | `...&limit=20&title=dracula` | recorded, trimmed to search fields |
| `search.json` | `author` (`Bram Stoker`) | `...&limit=20&author=Stoker` | recorded, 15 results, trimmed |
| `search.json` | `author` (full name, not used by the contract) | `...&limit=20&author=Bram%20Stoker` | recorded, real not-found |
| `search.json` | `noMatches` (`zzz-no-such-recording`) | `...&limit=20&title=zzz-no-such-recording` | recorded, real not-found (404 `{"error": ...}`) |
| `search.json` | `burst` (second query `frankenstein`) | `...&limit=20&title=frankenstein` | recorded, real not-found |
| `search.json` | pagination (not a CASES key) | `...&limit=20&title=dracula&offset=20` | recorded, real not-found |
| `paged.json` | `pagedQuery` (`synthetic-paged`) | `...&limit=20&title=synthetic-paged` and `...&offset=20` | synthetic (REF-204): a first page of 20 minimal records (ids 910001 to 910020) and a second page of 3 (910021 to 910023), because no real query has two pages in the trimmed set |
| `paged.json` | title-then-author fallback (not a CASES key) | `...&limit=20&title=Bram%20Stoker` | synthetic (REF-204): the same not-found body as the recorded ones; the plugin then asks `author=Stoker`, which `search.json` answers |
| `malformed.json` | `oneMalformed` (`one-malformed-record`) | `...&limit=20&title=one-malformed-record` | synthetic: 10 records, the third has no `title` |
| `malformed.json` | `htmlPage` (`html-error-page`) | `...&limit=20&title=html-error-page` | synthetic: 200 `text/html` error page |
| `malformed.json` | `rateLimited` (`rate-limited-30`) | `...&limit=20&title=rate-limited-30` | synthetic: 429, `retry-after: 30` |
| `malformed.json` | `serverError` (`server-error`) | `...&limit=20&title=server-error` | synthetic: 500 |
| `offline.json` | `cachedSearch` (`cached-search`) | `...&limit=20&title=cached-search` | synthetic: a 200 with a copy of the recorded `dracula` item, then an `offline` failure for the same request |
| `offline.json` | `uncachedOffline` (`uncached-offline`) | `...&limit=20&title=uncached-offline` | synthetic: `offline` failure |
| `details.json` | `details12` (`56`) | `...&extended=1&id=56` | recorded (The Secret Garden), trimmed to 12 of 27 sections |
| `details.json` | `unknownRecording` (`999999999`) | `...&extended=1&id=999999999` | recorded, real not-found |
| `details.json` | `downloadNoSize` (`10001`) | `...&extended=1&id=10001` | synthetic: copy of the trimmed `56` record with a different `url_iarchive` |
| `details.json` | `downloadMissingSection` (`10002`) | `...&extended=1&id=10002` | synthetic: copy of the trimmed `56` record with a different `url_iarchive` |
| `download.json` | `download12` (`56`) | `https://archive.org/metadata/secret_garden_librivox` | recorded, trimmed to the 12 64 kbps MP3 entries |
| `download.json` | `downloadNoSize` (`10001`) | `https://archive.org/metadata/secret_garden_nosize_librivox` | synthetic: copy of the real entries with one `size` removed (the plugin rejects it with `not-entitled`) |
| `download.json` | `downloadMissingSection` (`10002`) | `https://archive.org/metadata/secret_garden_missing_librivox` | synthetic: copy of the real entries with one section's file removed |
| `download.json` | `redirectFrom` | `https://archive.org/download/dracula_librivox/dracula_01_stoker_64kb.mp3` | 302, see the note below; the hop target is synthetic |
| `download.json` | redirect target | `https://dn720001.ca.archive.org/0/items/dracula_librivox/dracula_01_stoker_64kb.mp3` | synthetic empty 200 `audio/mpeg`; no audio was recorded |

### Note on the download redirect

The record run on 2026-12-10 saw the real archive answer `302` for `dracula_01_stoker_64kb.mp3` with a
`Location` on `dn720001.ca.archive.org`, and for `secretgarden_01_burnett_64kb.mp3` a `Location` on
`dn721803.ca.archive.org`. The manifest therefore declares `*.ca.archive.org` (owner decision of 2026-12-15) beside
`*.us.archive.org`. The fixture in `download.json` keeps the recorded status and uses the recorded
`dn720001.ca.archive.org` host in the `Location`; it was edited by hand (no network request was made to re-record),
so the hop target and its empty 200 answer remain synthetic.
No audio was downloaded, and the record run refused any hop off the two recorded hosts.

### Trimming

- Search items keep `id`, `title`, `description`, `url_librivox`, `url_iarchive`, `language`,
  `copyright_year`, `num_sections` and `authors`. Sections are removed from search items.
- Details keep `id`, `title`, `description`, `url_librivox`, `url_iarchive`, `language`, `copyright_year`,
  `authors`, `totaltimesecs`, and the first 12 `sections` (`id`, `section_number`, `title`, `listen_url`,
  `playtime`, `readers`). The real record has 27 sections; the scenario asserts 12.
- Archive metadata keeps `metadata.identifier`, `metadata.title` and the `files` entries of the 12 sections
  (`name`, `size`, `format`). Checksums and other archive fields are dropped.
- Only the `content-type` response header is kept, plus `location` for the redirect and `retry-after` for 429.
  Every other header was dropped.

## Re-recording

`make record-fixtures` re-records the recorded fixtures of this plugin from the real service, on the developer's
machine, before a release. It writes only `build/record-fixtures/org.golpo.librivox/` (one file per committed file,
same names, SDK fixture format), prints what differs from the committed files and changes nothing else. No tool writes
these committed files: a person copies a recording in after reading the differences.

- **What is asked:** every recorded request of these files, one at a time, with 2 seconds between two requests: a plain
  GET to `librivox.org` and `archive.org` only, over https, with no cookie and no credential. A 302 is recorded as it is;
  no redirect is followed, so the audio servers are never asked.
- **What is not asked:** the synthetic and hand-built entries: `malformed.json`, `offline.json`, `paged.json`,
  `search-archive.json`, the records 10001 and 10002 in `details.json`, and the two copies of the Secret Garden archive
  metadata in `download.json`. Their hop target (`dn720001.ca.archive.org`) is synthetic too.
- **Stops:** the first 429, 403 or 451 (a block), an answer over 1 MiB, or a failed request. What was answered before
  is still written and compared, and the run says how many requests were not asked.
- **Not recorded, by design:** `org.golpo.gutenberg` (no tool fetches gutenberg.org) and the debrid services (TorBox,
  Premiumize, the `debrid/` folder), whose answers hold personal data and keys.
- **Redaction:** only `content-type`, `location` and `retry-after` are kept from a response; secret-named fields are
  redacted before anything is written. The committed files are trimmed by hand, so the comparison reports a difference
  only where a committed field differs or is missing from the recording, not where the recording has more fields.

`make test-tools-record` tests the command against a stand-in service on 127.0.0.1; it asks no real service.

## Search by part of a title (task 7.7, 2026-12-26)

- `search-partial.json`: answers recorded from the public APIs on 2026-12-26 (20 requests): the feed's `title=^...`
  (starts with) for "Purcell", "purcell ode", "Pleasant Grove" and "misérables"/"miserables" (trimmed to the fields the plugin
  reads, at most 4 records), the not-found answers for the exact `title=Purcell`, `^grove`, `^A Pleasant Grove`, `^purcell xyz`
  and `author=^Stok`, the 500 of `title=^dracula&author=Stoker`, and archive.org's advanced search for "miserables" and
  "dracula stoker" (documents trimmed to `call_number`, `title`, `creator`). HAND-BUILT: the `call_number` of two of the three "grove"
  documents (recorded: titles and identifiers only; the id 21095 of "A Pleasant Grove" is recorded).
- `search-archive.json`: HAND-BUILT answers from archive.org for the older synthetic queries (empty lists; "bram stoker" reuses
  the documents recorded for "dracula stoker"), because the plugin now also asks archive.org when the feed gave under a page.
- The request URLs of `search.json`, `paged.json`, `malformed.json` and `offline.json` were edited from `title=X` to `title=%5EX`
  (the plugin now sends starts-with); their bodies are unchanged, and the real answer to `^dracula` was not recorded.
