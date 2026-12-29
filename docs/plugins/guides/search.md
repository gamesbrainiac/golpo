---
title: Search guide
targets: "1.4"
---

# Search guide

This guide shows you how to write a [plugin](glossary.md#plugin) with the `search` [capability](glossary.md#capability). The [manifest](glossary.md#manifest) declares the capability. The capability needs two [entry points](glossary.md#entry-point): `search` and `getDetails`.

The guide targets [host API](glossary.md#host-api) 1.4. It builds one small plugin, included from `examples/search/`, and explains each part. If you have not made a plugin yet, do [getting-started.md](getting-started.md) first.

The tables below cover the fields you must get right. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md) and [host-api.md](../reference/host-api.md).

## When to use search

Use `search` when your plugin lets the user find titles in a catalogue. The catalogue can be a store, a library or a public feed.

The host calls `search` 2 seconds after the user stops typing, if the query has 3 letters or more. It calls `search` at once when the user presses Search, also for a shorter query. It shows the items you return as a list. It keeps a finished answer in memory for 10 minutes and shows it again for the same query without a new call. A refresh by the user, an update of the plugin, or a change of its account or settings ends this. The host calls `getDetails` when the user opens one item, to show the description, the chapters and more.

`search` only lists titles. It gives no file. To let the host download a title, the plugin also needs the `source` capability, which has its own entry point.

A plugin that declares `search` must export both entry points. The types and the conformance suite refuse a plugin that leaves one out.

## Entry-point contract

Both entry points are exported async functions. The host calls one at a time for your plugin. A call has 30 seconds of wall-clock time and 2 seconds of CPU time. See [limits.md](../reference/limits.md) for the rest.

### `search(query, page)`

The host sends these arguments:

| Argument | Type | What it holds |
| --- | --- | --- |
| `query.text` | string | The words to search for. At most 256 characters. It can be empty, so handle that. |
| `query.author` | string, optional | The author the user filled in. Left out when the user left it empty. |
| `query.narrator` | string, optional | The narrator the user filled in. Left out when the user left it empty. |
| `page` | string or `null` | `null` for the first page. Otherwise the `nextPage` you returned for the previous page. |

Every query string is at most 256 characters, has no control characters or line breaks, and has no space at either end. A query that breaks this rule never reaches your plugin.

You return a search page:

| Field | Type | Rule |
| --- | --- | --- |
| `items` | list of items | Required. The host keeps the first 100 valid items. A missing or non-list `items` rejects the whole result. |
| `nextPage` | string, optional | An opaque token of 1 to 512 characters. Leave it out on the last page. An invalid token is dropped and paging ends. |

Each item has these fields:

| Field | Type | Rule |
| --- | --- | --- |
| `id` | string | Required. Opaque, 1 to 256 characters. The same title must always have the same id. A repeated id drops the later item. |
| `title` | string | Required. At most 300 characters. |
| `authors` | list of strings | Required. At most 20 names of at most 200 characters. |
| `narrators` | list of strings | Optional. The same rules as `authors`. |
| `durationSeconds` | integer | Optional. From 0 to 31536000. |
| `coverUrl` | string | Optional. HTTPS, printable ASCII, at most 2048 characters, no user name or password, default port. |
| `availability` | see below | Required. What the title costs the user. |
| `tags` | list of strings | Optional, since API 1.4. Your own short words, such as `M4B`. See [Tags on an item](#tags-on-an-item). |

`availability` is `'free'`, `'owned'`, or `{ credits: n }` where `n` is a whole number from 1 to 1000. A [credit](glossary.md#credit) is the unit that a title can cost. A price in money is not supported: an object with a `price` key drops the item.

The host drops an item that has a bad required field. It logs one warning for the whole page, and it does not count as a fault. A bad optional field is dropped alone, and the item stays. The `null` value counts as a field that is left out.

### Tags on an item

A tag is a short word about the title that your plugin knows, such as the file format `M4B` or `MP3`. The app shows your tags beside its own badges, in another style. A screen reader reads them after the title, the authors, the source and the app's own badge.

Set `apiVersion` to `1.4` in the manifest to use tags. Then return them on the item:

```json
{ "id": "dune", "title": "Dune", "authors": ["Frank Herbert"], "availability": "free", "tags": ["M4B", "Unabridged"] }
```

The rules for `tags`:

- At most 3 tags for each item. The app keeps the first 3 good ones, in your order.
- At most 16 characters in each tag.
- Plain text on one line. The app removes control, bidi and zero-width characters, as in a title.
- No tag that reads like a badge of the app: `Play`, `Owned`, `In library`, `In your library`, `Free`, `Free text`, or any tag with the word `credit` or `credits`. Case, punctuation and accents added to a letter do not matter.
- No price: no currency sign, no currency name or code such as `USD`, no word `price`, and no bare amount such as `9.99`.
- No tag twice. Case does not matter.

A tag that breaks a rule is dropped. It is never cut, and the item always stays. The activity log of the plugin holds one warning for the whole answer, with the reasons. They are `empty`, `too-long`, `wrong-type`, `reserved-tag`, `price-tag`, `duplicate-tag`, and `too-many` for tags after the third. `golpo-plugin test --conformance` shows the same reasons as warnings.

Send a tag only when the source tells you the fact. Do not guess a format, and do not make a request for each item to find it out. Leave `tags` out when you do not know.

**Older versions.** With an `apiVersion` below `1.4` the app drops the whole list with the reason `needs-newer-api` and keeps the item. An app that supports only API 1.3 does not know tags and refuses a plugin that declares `1.4`. If tags are not worth that to you, keep the lower `apiVersion` and leave them out.

The app also keeps the tags of an item in its 10-minute memory of search results. When two plugins find the same book, each result keeps its own tags. The details screen does not show tags.

### `getDetails(id)`

The host sends the `id` of an item from one of your search pages. You return the item fields from the table above, with an `id` equal to the one you were asked for. A different `id` rejects the whole result with `id-mismatch`. The host counts a rejected result as a plugin fault.

These optional fields come on top of the item fields. A bad value drops that field alone:

| Field | Type | Rule |
| --- | --- | --- |
| `description` | string | At most 10000 characters. |
| `publisher` | string | At most 200 characters. |
| `releaseDate` | string | `YYYY`, `YYYY-MM` or `YYYY-MM-DD`. |
| `language` | string | A canonical BCP 47 tag, such as `en`. At most 35 characters. |
| `series` | object | `name` (required, at most 200 characters) and `position` (optional, from 0 to 100000). |
| `chapters` | list | At most 1000 entries. Each has a `title` and an optional `durationSeconds`. One bad chapter drops the whole list. |
| `sampleUrl` | string | An audio sample. HTTPS, and its host must match `permissions.network`. |
| `sizeBytes` | integer | The total size of the download in bytes. Leave it out when you do not know it. |
| `acquireMethods` | list of strings | `free` or `credit`. |

When the store no longer lists the id, throw `not-entitled` with the reason `not-found`. See the section on error handling.

## Worked example

The example plugin searches a sample store at `books.example.org`. It lives in `docs/plugins/examples/search/` in the [Golpo repository](https://github.com/gamesbrainiac/golpo) and has its own manifest, fixtures, conformance file and tests:

```text
examples/search/
  manifest.json
  package.json
  tsconfig.json
  conformance.json
  fixtures/store.json
  src/index.ts
  src/golpo-grants.d.ts
  test/search.test.ts
```

The manifest declares the capability and the one network domain the plugin may reach:

<!-- include: ../examples/search/manifest.json -->

`src/golpo-grants.d.ts` repeats what the manifest grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other. Here is the whole plugin. The page runs it on the SDK harness. It calls `search` for the query `dune` on the first page. The sample store's answer comes from `fixtures/store.json`, and the network is never used. The call and its result follow the code:

<!-- include: ../examples/search/src/index.ts run entry=search manifest=../examples/search/manifest.json fixtures=../examples/search/fixtures -->

```json input
[{ "text": "dune" }, null]
```

```json output
{
  "items": [
    {
      "id": "dune",
      "title": "Dune",
      "authors": ["Frank Herbert"],
      "narrators": ["Scott Brick", "Orlagh Cassidy"],
      "durationSeconds": 78900,
      "coverUrl": "https://covers.example.org/dune.jpg",
      "availability": "free"
    },
    {
      "id": "dune-messiah",
      "title": "Dune Messiah",
      "authors": ["Frank Herbert"],
      "narrators": null,
      "durationSeconds": 40000,
      "coverUrl": null,
      "availability": { "credits": 2 }
    }
  ],
  "nextPage": "2"
}
```

Read the plugin in four parts.

**The mapping.** `toItem` turns a store book into an item. The store gives no price, so a book is `free`. A book with `credits` has that availability. Fields the store does not give become `null`, which the host treats as left out.

**Paging.** The store numbers its pages, so the page number is the token. The store says `next` when another page exists, and the plugin returns it as `nextPage`. On the last page the plugin leaves `nextPage` out. The plugin checks a token before it uses it in a URL, and refuses one it did not make.

**The request.** `host.fetch` exists because the manifest lists a network domain. A request to any other domain fails. The plugin reads the body as text and parses it after it checks the status. The section on common mistakes says why.

**The failures.** `fail` turns a store answer that is not HTTP 200 into one of the five error codes. `getDetails` also turns a 404 into `not-found`. The next section explains the choices.

## Error handling

A plugin reports a failure with `throw host.PluginError(code, message, options)`. The host knows five codes. The tables in [errors.md](../reference/errors.md) show what the host does for each.

A search plugin may set only the reasons `cancelled` and `not-found`. It never throws `plugin-fault`. For any other failure, pick the nearest of the other codes and put the detail in the message. The host cuts the message to 200 characters and hides secrets in it.

| What went wrong | Throw | Notes |
| --- | --- | --- |
| The store answers 429 or 503 | `rate-limited` | Pass `retryAfterSeconds` from the `Retry-After` header. The host honours it, rounds it up and caps it at 3600. |
| The store answers another status that is not 200, or an answer you cannot read | `network` | Put the status in the message. A 5xx is `network` too. |
| `getDetails` asks for an id the store does not list | `not-entitled` with reason `not-found` | Use the reason only here. |
| A page token that your plugin did not make | `network` | Say in the message that the token is unknown. |
| The store needs a sign-in the user has not made | `auth-required` | Only a plugin with the `account` capability can offer a sign-in. |

A request that fails inside `host.fetch` rejects with a `network` error that the host made, with a reason such as `offline` or `timeout`. Let it pass through. Do not catch it and throw a new one, because the reason is useful to the host.

Do not throw `plugin-fault` or any value that is not a `host.PluginError`. The host reports both as a fault with the reason `exception`. A plugin that makes 5 faults within 10 minutes is suspended.

A reason you set on `rate-limited` or `network` is dropped. A retry hint on any code except `rate-limited` is ignored.

### Limiting the load on the store

The [sandbox](glossary.md#sandbox) has no timers and the host does not space your calls. A plugin cannot wait and try again. You limit the load on the store in three ways:

- Cap the requests of one call. The example makes one request per call. If you need more, count them and stop at a fixed number.
- Cache answers in `host.storage`, so a repeat of a query does not send a request.
- Honour 429 and 503. Throw `rate-limited` with the `Retry-After` seconds, and send no more requests in that call.

This sample caches an answer for ten minutes. It keeps the cache small, because the storage quota is 1 MiB, and an entry over the quota is a fault:

```ts typecheck manifest=../examples/search/manifest.json
const TTL_MS = 10 * 60 * 1000;
const MAX_ENTRY_CHARS = 64 * 1024;

export async function cachedGet(url: string): Promise<string> {
  const key = `cache:${url}`;
  const stored = await host.storage.get(key);
  const { at, body } = (stored ?? {}) as { at?: unknown; body?: unknown };
  if (typeof at === 'number' && typeof body === 'string' && Date.now() - at < TTL_MS) return body;
  const response = await host.fetch(url);
  if (response.status !== 200) throw host.PluginError('network', `the store answered HTTP ${response.status}`);
  if (key.length <= 256 && response.body.length <= MAX_ENTRY_CHARS) await host.storage.set(key, { at: Date.now(), body: response.body });
  return response.body;
}
```

A storage key is at most 256 characters, so the sample skips the cache for a long URL. A real plugin should also remove old entries.

## Testing with the harness

The SDK runs your bundle in the same sandbox as the app, with the network replaced by recorded fixtures. You have two tools. Run them from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs `golpo-plugin test --conformance`. It builds the plugin, calls the entry points the way the host does, and judges the answers with the app's own rules. It needs no network. The checks for `search` are:

| Check | What it holds the plugin to |
| --- | --- |
| `search.entry-points` | Both entry points are exported. |
| `search.result-shape` | Each result passes the app's validators. A rejection fails. Data the app would drop is a warning. |
| `search.error-taxonomy` | Failures are `host.PluginError` with one of the four codes you may throw. A scenario you list in `conformance.json` must give the code you expect. |
| `search.limits` | No CPU, time, memory or size limit is hit. |
| `search.stable-ids` | The same query returns the same ids in the same order. |
| `search.paging` | A page token returns the next page, never the same page. |

The checks need sample data. `conformance.json` beside the manifest holds it: the queries, how many pages to follow, the id for `getDetails`, and the failures to expect. Without the file the suite uses a generic query. The example's file is:

<!-- include: ../examples/search/conformance.json -->

Each `host.fetch` request must have a fixture in `fixtures/`, or the call fails. The file `fixtures/store.json` of the example answers every request in the conformance file. It includes a 429 with `Retry-After: 30` for the query `busy`. It includes a 404 for the id `gone`.

The conformance suite cannot check everything. It judges only the calls that `conformance.json` and the fixtures reach. It cannot check cancellation or secrets in logs. Write your own tests for the rest.

The example has such tests in `test/search.test.ts`. They use `bundlePlugin` and `MockHost` from the SDK, load the bundle in the harness, and call `search` and `getDetails` with the fixtures. They check the mapping, the paging, the author filter, the retry hint and the `not-found` error. Copy the pattern for your own plugin: add `vitest` to your project and run `npx vitest run`.

## Common mistakes

- **Throwing `plugin-fault` or an `Error`.** The host reports it as a fault with the reason `exception`, and it counts toward suspension. Use `network` with the detail in the message.
- **Setting a reason the host drops.** A reason on `rate-limited` or `network` is lost. Only `cancelled` and `not-found` are kept.
- **Treating a 4xx or 5xx as success.** `host.fetch` resolves for every HTTP answer. Check `response.status` before you read the body.
- **Asking for `responseType: 'json'` before you look at the status.** An error page that is not JSON rejects with `network` and the reason `invalid-json`. You never see the status. Read text, check the status, then parse.
- **Waiting for a retry.** The sandbox has no timers. Throw `rate-limited` with `retryAfterSeconds` and return.
- **Changing ids.** The same title needs the same id on every call. `getDetails` must return the id it was asked for, or the host rejects the result.
- **A page token that never ends.** Leave out `nextPage` on the last page. A token that returns the same page again fails `search.paging`.
- **A price in money.** Use `credits` for a cost in credits. Any object with a `price` key drops the item.
- **Forgetting the domain.** A request needs the host in `permissions.network` and the grant in `src/golpo-grants.d.ts`. Without them `host.fetch` fails or does not exist.
- **An unbounded cache.** A write over the 1 MiB quota is a `plugin-fault` with the reason `storage-quota`. Limit the entries and their size.
- **Secrets in messages.** The host hides the secrets it knows. Even so, never put a token or a cookie in an error message or a log.
