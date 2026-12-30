---
title: Metadata guide
targets: "1.4"
---

# Metadata guide

This guide shows you how to write a [plugin](glossary.md#plugin) with the `metadata` [capability](glossary.md#capability). The [manifest](glossary.md#manifest) declares the capability. The capability needs one [entry point](glossary.md#entry-point): `lookupMetadata`.

The guide targets [host API](glossary.md#host-api) 1.4. It builds one small plugin, included from `examples/metadata/`, and explains each part. The example follows the Open Library plugin that comes with the app. If you have not made a plugin yet, do [getting-started.md](getting-started.md) first.

The tables below cover the fields you must get right. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md) and [host-api.md](../reference/host-api.md).

## When to use metadata

Use `metadata` when your plugin can describe a book that the user already has. The source can be a catalogue, a library service or a database of books. The user gets better details and a cover for an imported book.

The host calls `lookupMetadata` with what it knows about one book: the title, the authors and sometimes an ISBN. You return a list of candidates. Each candidate is a possible match for the book, with a confidence that says how sure you are.

The host shows the candidates for the user to choose from. It may also pick one itself when the confidence is high. The host decides where that line is, so do not tune your numbers to it. Give an honest confidence.

`metadata` only describes books. It does not search a store and it gives no file. To list titles for the user to find, use the `search` capability, described in [search.md](search.md). A plugin can declare both.

The cover is part of a candidate. There is no separate entry point for covers: you return the address of the cover image in the field `coverUrl`.

### The metadata plugins from Golpo

Golpo has two metadata plugins of its own. Look at them before you write one, because yours may not be needed.

| Plugin | Where its data comes from | Which edition has it |
| --- | --- | --- |
| Open Library | The open catalogue of Open Library, covers included. | Both. |
| Audnexus | The public Audnexus service, which takes its data from Audible's catalogue. Covers load from an Amazon server, `m.media-amazon.com`. | Golpo Open, on Android and iPhone. |

Audnexus knows audiobooks: it also gives narrators, series and the length. It needs no account. Golpo Open offers it under Settings, Plugins, Add plugin, and never installs it by itself. The consent screen names both websites before the user installs it.

A lookup sends the title and the first author of the book to the service. When the app then loads a cover, Amazon's server sees the address of the device, as any website does.

## Entry-point contract

`lookupMetadata` is an exported async function. The host calls one entry point at a time for your plugin. A call has 30 seconds of wall-clock time and 2 seconds of CPU time. See [limits.md](../reference/limits.md) for the rest.

### `lookupMetadata(query)`

The host sends one query:

| Field | Type | What it holds |
| --- | --- | --- |
| `title` | string | The title to match. At most 300 characters. |
| `authors` | list of strings | The authors to match. At most 20 names of at most 200 characters. The list can be empty. |
| `isbn` | string, optional | An ISBN-10 or ISBN-13, digits only. A final `X` is allowed. The host does not check the check digit. |
| `asin` | string, optional | An ASIN: exactly 10 letters or digits. |

The host removes hyphens and spaces from the ISBN before it calls you. A query that breaks a rule never reaches your plugin. Your plugin still has to check the check digit of the ISBN, because a book can carry a wrong one.

You return a list of candidates. The host keeps the first 10 valid candidates and sorts them by `confidence`, highest first. Candidates with the same confidence keep your order. An empty list is a good answer: it means the source does not know the book.

A candidate is an item with the details fields and a confidence. These fields are the base item:

| Field | Type | Rule |
| --- | --- | --- |
| `id` | string | Required. Opaque, 1 to 256 characters. A repeated id drops the later candidate. |
| `title` | string | Required. At most 300 characters. |
| `authors` | list of strings | Required. At most 20 names of at most 200 characters. The list can be empty. |
| `narrators` | list of strings | Optional. The same rules as `authors`. |
| `durationSeconds` | integer | Optional. From 0 to 31536000. |
| `coverUrl` | string | Optional. The cover lookup field. HTTPS, printable ASCII, at most 2048 characters, no user name or password, default port. |
| `availability` | see below | Required, even though a metadata plugin gives no download. |

`availability` is `'free'`, `'owned'`, or `{ credits: n }` for a cost in [credits](glossary.md#credit). A metadata plugin cannot say what a title costs in a store, so the example and the Open Library plugin always return `'free'`.

These optional fields describe the book. A bad value drops that field alone and the candidate stays:

| Field | Type | Rule |
| --- | --- | --- |
| `description` | string | At most 10000 characters. |
| `publisher` | string | At most 200 characters. |
| `releaseDate` | string | `YYYY`, `YYYY-MM` or `YYYY-MM-DD`. |
| `language` | string | A canonical BCP 47 tag, such as `en`. At most 35 characters. |
| `series` | object | `name` (required, at most 200 characters) and `position` (optional, from 0 to 100000). |

Candidates also carry the other details fields of `getDetails`: `chapters`, `sampleUrl`, `sizeBytes` and `acquireMethods`. A metadata plugin has no use for them. [entry-points.md](../reference/entry-points.md) lists them.

The last field is the one that is new in this capability:

| Field | Type | Rule |
| --- | --- | --- |
| `confidence` | number | Required. From 0 to 1. A candidate with a missing or out-of-range confidence is dropped. |

The host drops a candidate that has a bad required field. It logs a warning for the whole list, and it does not count as a fault. A result that is not a list rejects the whole call. Leave out a field that you do not have. The value `null` also counts as left out, but the example leaves the field out.

### Confidence

Confidence is a number from 0 to 1. It is your estimate that the candidate is the book in the query. Use these rules:

- Give 1 only when an identifier proves the match. An ISBN that the source knows is such proof.
- Give a number below 1 for a match by title and authors. Cap it, so that a text match never ties with an ISBN match.
- Make the number deterministic. The same query and the same source answer must give the same confidence.
- Let a better match have a higher number. The host sorts on it.

The example computes the confidence of a text match as `0.7 * title similarity + 0.3 * author agreement`, capped at 0.95. The similarity of two texts is 1 minus the edit distance divided by the length of the longer one. The plugin first ignores case, accents and punctuation. The author agreement is the best similarity of the first queried author to any author of the record. A query with no author gives an agreement of 0.

For the query "Dracula" by "Bram Stoker", the example scores these records:

| Record | Title similarity | Author agreement | Confidence |
| --- | --- | --- | --- |
| "Dracula" by Bram Stoker | 1 | 1 | 0.95 (the raw 1 is capped) |
| "Dracula" with no author | 1 | 0 | 0.7 |
| "Dracula's Guest" by Bram Stoker | about 0.47 | 1 | about 0.63 |

## Worked example

The example plugin looks books up in a sample catalogue at `catalogue.example.org`. It lives in `docs/plugins/examples/metadata/` in the [Golpo repository](https://github.com/gamesbrainiac/golpo) and has its own manifest, fixtures, conformance file and tests:

```text
examples/metadata/
  manifest.json
  package.json
  tsconfig.json
  conformance.json
  fixtures/catalogue.json
  src/index.ts
  src/golpo-grants.d.ts
  test/metadata.test.ts
```

The Open Library plugin is split over several files (`src/isbn.ts`, `src/text.ts`, `src/fields.ts` and `src/client.ts`). This page shows one file. So the example is a shorter copy that keeps the same logic, in one file, against a fictional catalogue with the same record shapes. The real plugin does more in four places. It reads more date formats and language codes. It keeps its cache as a least-recently-used list of 200 entries. It reads `Retry-After` as an HTTP date too. It checks the key of the work record more strictly. For the full version, read `plugins/org.golpo.openlibrary/` in the repository after this guide.

The manifest declares the capability and the one network domain the plugin may reach:

<!-- include: ../examples/metadata/manifest.json -->

`src/golpo-grants.d.ts` repeats what the manifest grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other. Here is the whole plugin. The page runs it on the SDK harness. It calls `lookupMetadata` for the book "Dracula" with a valid ISBN. The catalogue's answers come from `fixtures/catalogue.json`, and the network is never used. The call and its result follow the code:

<!-- include: ../examples/metadata/src/index.ts run entry=lookupMetadata manifest=../examples/metadata/manifest.json fixtures=../examples/metadata/fixtures -->

```json input
[{ "title": "Dracula", "authors": ["Bram Stoker"], "isbn": "9780141439846" }]
```

```json output
[
  {
    "id": "OL1M",
    "title": "Dracula",
    "authors": ["Bram Stoker"],
    "availability": "free",
    "confidence": 1,
    "description": "Count Dracula leaves Transylvania for England.",
    "publisher": "Penguin Classics",
    "releaseDate": "2003",
    "language": "en",
    "coverUrl": "https://covers.example.org/b/id/12345-L.jpg"
  }
]
```

Read the plugin in seven parts.

**The ISBN path.** `normalizeIsbn` removes hyphens and spaces and checks the check digit of an ISBN-13 or an ISBN-10. A wrong digit gives no ISBN, so no request is sent for it. `lookupByIsbn` asks the catalogue for that edition. When the catalogue knows it, the plugin returns exactly one candidate with confidence 1. The edition names its authors only by key, so the plugin takes the author names from the query. The description lives in a second record, the work, which is a second request.

**The fall-back.** When the catalogue answers 404 for the ISBN, or the query has no valid ISBN, `lookupMetadata` calls `lookupByText`. Open Library works the same way: a 404 is a miss, not an error.

**The text path.** `lookupByText` searches by title and the first author, reads up to 10 records and gives each a confidence with `textConfidence`. It skips a record with no key or no title and keeps only the first record of a repeated id. It sorts by confidence. The sort is stable, so the same answer always gives the same list.

**The fields.** `present` removes every field that has no value. A record with no cover has no `coverUrl` key at all, and a record with no publisher has no `publisher` key. This is what the Open Library plugin does too: it never sends `null` and it never invents a value. The catalogue names no series, so `series` is never set.

**The cover.** `cover` builds the address of the large cover from a cover id. When the record has no cover id, it builds the address from the ISBN. The plugin only builds the text of the address. It never requests the image and never reads image bytes. The Open Library plugin also lists its cover host in the manifest.

**What leaves the device.** The ISBN path sends the ISBN and the key of the work record. The text path sends the title and the first author, and nothing else. The ASIN, the other authors and the whole library stay on the device, and the plugin sets no header. Send only what the lookup needs. The user imported the book for their own use, not for the catalogue's records.

**The request cap and the cache.** `Client` is made once for each call and counts its requests. It stops at 2: the ISBN path uses both, and the fall-back after a 404 uses both too. A failure of the second request on the ISBN path costs only the description. `Client` also keeps each usable answer in `host.storage` for 24 hours. An answer from the cache is not a request, so it does not count against the cap. It does not keep a 429, a 5xx, a page that does not parse or an answer over 64 KiB. The Open Library plugin also keeps its cache to 200 entries, so it stays inside the storage quota. The example skips that step, and a real plugin must not.

## Error handling

A plugin reports a failure with `throw host.PluginError(code, message, options)`. The host knows five codes. The tables in [errors.md](../reference/errors.md) show what the host does for each.

A metadata plugin may set only the reasons `cancelled` and `not-found`. It never throws `plugin-fault`. For any other failure, pick the nearest of the other codes and put the detail in the message. The host cuts the message to 200 characters and hides secrets in it.

A metadata plugin rarely needs a reason. A book that the source does not know is not an error. Return an empty list, or fall back to the next way to look it up.

| What went wrong | Throw | Notes |
| --- | --- | --- |
| The source answers 429 | `rate-limited` | Pass `retryAfterSeconds` from the `Retry-After` header. The host honours it, rounds it up and caps it at 3600. The example uses 60 when the header is missing. |
| The source answers 5xx, including 503 | `network` | Put the status in the message. Set no reason. The Open Library plugin does this, and so does the example. |
| The source answers another status that is not 200, or a body you cannot read | `network` | Say in the message what was wrong. An ISBN that the source does not know is the exception: the 404 means no match. |
| The source needs a sign-in the user has not made | `auth-required` | Only a plugin with the `account` capability can offer a sign-in. |

A plugin may choose to map 503 to `rate-limited` with the `Retry-After` seconds, as the search guide does. This is a choice of each plugin. The Open Library plugin treats 503 as a server error and uses `network`.

A request that fails inside `host.fetch` rejects with a `network` error that the host made, with a reason such as `offline` or `timeout`. Let it pass through. Do not catch it and throw a new one, because the reason is useful to the host. The lookup cache helps here. A device that is offline gets the cached answer of an identical lookup under 24 hours old. Otherwise it gets the host's `network` error with the reason `offline`.

Do not throw `plugin-fault` or any value that is not a `host.PluginError`. The host reports both as a fault with the reason `exception`. A plugin that makes 5 faults within 10 minutes is suspended.

A reason you set on `rate-limited` or `network` is dropped. A retry hint on any code except `rate-limited` is ignored.

### Limiting the load on the source

The [sandbox](glossary.md#sandbox) has no timers and the host does not space your calls. A plugin cannot wait and try again. You limit the load on the source in three ways:

- Cap the requests of one call. The example sends at most 2. Count them and throw `network` when a third would be needed.
- Cache answers in `host.storage`, so a repeat of a lookup does not send a request.
- Honour 429. Throw `rate-limited` with the `Retry-After` seconds, and send no more requests in that call.

## Testing with the harness

The SDK runs your bundle in the same sandbox as the app, with the network replaced by recorded fixtures. You have two tools. Run them from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs `golpo-plugin test --conformance`. It builds the plugin, calls the entry point the way the host does, and judges the answers with the app's own rules. It needs no network. The checks for `metadata` are:

| Check | What it holds the plugin to |
| --- | --- |
| `metadata.entry-points` | `lookupMetadata` is exported. |
| `metadata.result-shape` | Each result passes the app's validators. A rejection fails. Data the app would drop is a warning. |
| `metadata.error-taxonomy` | Failures are `host.PluginError` with one of the four codes you may throw. A scenario you list in `conformance.json` must give the code you expect. |
| `metadata.limits` | No CPU, time, memory or size limit is hit. |

The checks need sample data. `conformance.json` beside the manifest holds it: the queries to send and the failures to expect. Without the file the suite uses a generic query. The example's file is:

<!-- include: ../examples/metadata/conformance.json -->

It sends three queries. The first has a valid ISBN. The second has only a title and authors. The third has an ISBN that the catalogue does not know. Each `host.fetch` request must have a fixture in `fixtures/`, or the call fails. The file `fixtures/catalogue.json` answers every request in the conformance file. It includes a 429 with `Retry-After: 30` for the title "Busy" and a 500 for the title "Broken".

The conformance suite cannot check everything. It judges only the calls that `conformance.json` and the fixtures reach. It cannot check the confidence you chose, what you send, or the age of a cache entry. Write your own tests for the rest.

The example has such tests in `test/metadata.test.ts`. They use `bundlePlugin`, `MockHost` and `MockClock` from the SDK, load the bundle in the harness, and call `lookupMetadata` with the fixtures. They check the confidence of both paths and the order of the candidates. They check that absent fields stay absent and which requests were sent. They also check the error codes and the 24-hour cache. Copy the pattern for your own plugin: add `vitest` to your project and run `npx vitest run`.

## Common mistakes

- **Giving confidence 1 to a text match.** Only an identifier proves a match. Cap a text match below 1, so the host can tell the two apart.
- **A random or unstable confidence.** The same query must give the same number. Sort stably, so equal numbers keep the source's order.
- **Sending `null` for a missing field.** The host accepts it, but leaving the field out is clearer. Never invent a value.
- **Leaving out `availability`.** The base item requires it, even in a metadata plugin. A candidate without it is dropped. Use `'free'`.
- **Trusting the ISBN.** The host removes hyphens and spaces but does not check the check digit. Check it, and do not send a wrong ISBN to the source.
- **Sending too much.** Send the title and the first author, or the ISBN. Do not send the other fields of the query, ids of the device or the library, or custom headers.
- **Downloading the cover.** Return the address in `coverUrl`. Do not fetch the image and do not return its bytes.
- **Throwing `plugin-fault` or an `Error`.** The host reports it as a fault with the reason `exception`, and it counts toward suspension. Use `network` with the detail in the message.
- **Treating a miss as an error.** A book the source does not know gives an empty list or the next lookup, not a thrown error.
- **Treating a 4xx or 5xx as success.** `host.fetch` resolves for every HTTP answer. Check `response.status` before you read the body.
- **Asking for `responseType: 'json'` before you look at the status.** An error page that is not JSON rejects with `network` and the reason `invalid-json`. You never see the status. Read text, check the status, then parse.
- **Waiting for a retry.** The sandbox has no timers. Throw `rate-limited` with `retryAfterSeconds` and return.
- **No request cap.** A lookup that follows links without a limit loads the source. Count your requests and stop.
- **An unbounded cache.** A write over the 1 MiB quota is a `plugin-fault` with the reason `storage-quota`. Limit the entries and their size.
- **Caching failures.** Cache only an answer that you could use. A cached 5xx keeps a good lookup failing for 24 hours.
- **Forgetting the domain.** A request needs the host in `permissions.network` and the grant in `src/golpo-grants.d.ts`. Without them `host.fetch` fails or does not exist.
