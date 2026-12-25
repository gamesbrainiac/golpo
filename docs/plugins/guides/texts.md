---
title: Texts guide
targets: "1.2"
---

# Texts guide

This guide shows you how to write a [plugin](glossary.md#plugin) with the `texts` [capability](glossary.md#capability). The [manifest](glossary.md#manifest) declares the capability. The capability needs two [entry points](glossary.md#entry-point): `searchTexts` and `getTextDownload`.

The guide targets [host API](glossary.md#host-api) 1.1. Its worked example is the first-party Project Gutenberg plugin, which the guide includes from `plugins/org.golpo.gutenberg/` by path. If you have not made a plugin yet, do [getting-started.md](getting-started.md) first.

The tables below cover the fields you must get right. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md) and [limits.md](../reference/limits.md).

## When to use texts

Use `texts` when your plugin lets the user find an ebook or a plain text for an audiobook they own. The catalogue can be a public library of free books, a store or a feed.

The host calls `searchTexts` when the user looks for a text to read along with a book. It shows the items you return as a list. When the user picks one format of one item, the host calls `getTextDownload`. You return a [descriptor](glossary.md#descriptor): one file address. The host downloads the file itself. The plugin never writes a file.

A plugin that declares `texts` must export both entry points. The types and the conformance suite refuse a plugin that leaves one out.

### Companion texts only

A text exists in Golpo only as a companion to an audiobook. Each audiobook has at most one linked text. The app never opens a text file on its own, and it never lists texts apart from their audiobook. So a `texts` plugin is not an ebook store and does not turn Golpo into a general ebook reader. A text item has no price and no availability: the host drops an item that has one.

### No DRM

Golpo does not support ebooks with DRM. The app rejects an EPUB or MOBI that is encrypted or protected. The message says "This book is protected by DRM and cannot be used in Golpo". It never tries to remove or bypass DRM, and it never asks for or stores a key for a text. So a text descriptor cannot carry a [content key](glossary.md#content-key): the host rejects one. Offer only files without DRM. If a catalogue mixes protected and open files, leave the protected ones out of `formats`.

### The first-party example is a demonstration

The Project Gutenberg plugin shows how a texts plugin is built. It is not a finished service. Read this before you copy it:

- Its catalogue is a frozen, cut-down copy of the Project Gutenberg catalogue file. It was downloaded once, on 2026-12-16, and shipped inside the plugin. It is never refreshed, and nobody should download it again.
- `searchTexts` searches that copy inside the [sandbox](glossary.md#sandbox) and sends no request. So a title added to Project Gutenberg after that day is not found.
- `getTextDownload` builds the address of one file on `www.gutenberg.org`. The host's download manager fetches that one file when the user chooses it.
- Its User-Agent contact address is a placeholder, and the plugin is not shipped for real use.

A plugin for a live catalogue calls its service with `host.fetch` in `searchTexts` instead of searching a frozen copy. Everything else in this guide applies to both kinds.

### What the app does today

The host package validates both entry points. It checks every query, page token and result, backs off after a `rate-limited` answer and asks again for a descriptor that is about to expire. The host package tests all of it. The app screens that find a text through plugins are not wired to this yet. A plugin of this kind is ready before the app shows it. This guide describes the behaviour the host has.

## Entry-point contract

Both entry points are exported async functions. The host calls one at a time for your plugin. A call has 30 seconds of wall-clock time and 2 seconds of CPU time. See [limits.md](../reference/limits.md) for the rest.

### The manifest

The manifest lists `texts` in `capabilities`. A plugin that only finds texts needs no other capability. Add `permissions.network` with the hosts of the files you hand out, because the host refuses a file address on any other host. The host also refuses an address that is not HTTPS.

### `searchTexts(query, page)`

The host sends these arguments:

| Argument | Type | What it holds |
| --- | --- | --- |
| `query.text` | string | The words to search for. At most 256 characters. It can be empty, so handle that. |
| `query.author` | string, optional | The author the user filled in. Left out when the user left it empty. |
| `query.language` | string, optional | A canonical BCP 47 tag, such as `en`. Use it to restrict the results. Left out when the host has none. |
| `page` | string or `null` | `null` for the first page. Otherwise the `nextPage` you returned for the previous page. |

Every query string has no control characters or line breaks and no space at either end. A bad query or page never reaches your plugin: the host answers `invalid-argument` itself.

You return a text search page:

| Field | Type | Rule |
| --- | --- | --- |
| `items` | list of text items | Required. The host keeps the first 100 valid items. A missing or non-list `items` rejects the whole result. |
| `nextPage` | string, optional | An opaque token of 1 to 512 characters. Leave it out on the last page. |

The host keeps no paging state. It does not stop a plugin that returns the same `nextPage` for ever, so never do that.

Each text item has these fields:

| Field | Type | Rule |
| --- | --- | --- |
| `id` | string | Required. Opaque, 1 to 256 characters. The host passes it back to `getTextDownload`. The same text must always have the same id, and the ids of one page are distinct. |
| `title` | string | Required. At most 300 characters. |
| `authors` | list of strings | Required. At most 20 names of at most 200 characters. The list may be empty. |
| `language` | string, optional | A BCP 47 tag. A tag that is not valid is dropped and the item stays. |
| `formats` | list of offers | Required. At least one valid entry, or the host drops the item. |

An item with `availability` or `price` set to anything but `null` is dropped. A text has neither.

The host drops an item that has a bad required field. It logs one warning for the whole page, and it does not count as a fault. A bad optional field is dropped alone.

### The formats of a text

A text is offered in up to three file types. The host writes a format in lower case, always:

| Format | What the file is |
| --- | --- |
| `epub` | An EPUB book. |
| `mobi` | A Kindle file. |
| `txt` | Plain text. |

Any other value is refused. In a `formats` entry the host removes the entry. In a descriptor it rejects the whole descriptor. Each entry of `formats` has these fields:

| Field | Type | Rule |
| --- | --- | --- |
| `format` | string | Required. `epub`, `mobi` or `txt`. A repeated format is removed, and the first entry stays. |
| `label` | string, optional | Text for the user, such as "EPUB with images". At most 100 characters. A bad label is dropped and the entry stays. |
| `sizeBytes` | integer, optional | The size of the file in bytes. A value that is not a whole number of at least 0 is ignored. |

The host reads at most 16 entries. Offer only the formats you can really serve for that text. The user picks one of them, and the host asks for exactly that one.

### `getTextDownload(id, format)`

The host sends the `id` of an item from one of your search pages and one of its formats. You return a text descriptor:

| Field | Type | Rule |
| --- | --- | --- |
| `file` | object | Required. Exactly one file. A `files` list is refused. |
| `file.url` | string | Required. HTTPS, on a host of `permissions.network`. |
| `file.sizeBytes` | integer, optional | From 1 to 104857600 (100 MiB). Leave it out when you do not know it. Any other value rejects the descriptor. |
| `file.sha256` | string, optional | The SHA-256 of the file as served: exactly 64 hex digits. Leave it out when the source gives none. |
| `file.headers` | object, optional | Request headers the host sends for the file. At most 16. A header the host owns, and every `proxy-*` header, is refused. |
| `format` | string | Required. It must equal the format you were asked for, or the host rejects the descriptor. |
| `expiresAt` | string, optional | RFC 3339. When it is within 60 seconds, the host calls `getTextDownload` again before it starts the transfer, at most 3 times. |
| `contentKey` | `null` | Do not give one. A text download is never encrypted, and any other value rejects the descriptor. |

When the text lacks the format you were asked for, or the store no longer lists the id, throw `not-entitled` with the reason `not-found`. The next sections show how.

## Worked example

The worked example is the Project Gutenberg plugin. This guide includes its real files, so the page cannot differ from the plugin. The plugin lives in `plugins/org.golpo.gutenberg/` and has this layout:

```text
plugins/org.golpo.gutenberg/
  manifest.json
  conformance.json
  FILE-HOSTS.md
  src/index.ts
  src/search.ts
  src/download.ts
  src/contact.ts
  src/golpo-grants.d.ts
  src/catalogue/index.generated.ts
  test/
```

`src/catalogue/index.generated.ts` is the frozen catalogue. A script wrote it once from the Project Gutenberg catalogue file, and the script refuses to run again. This guide does not show it, because it is one 2 MB line of data. `FILE-HOSTS.md` records the one host that the file addresses use and the address patterns, which a person checked by hand.

The manifest declares the capability, the one network host the files come from and two settings:

<!-- include: ../../../plugins/org.golpo.gutenberg/manifest.json -->

`src/golpo-grants.d.ts` repeats what the manifest grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other. Here is the plugin's entry file. It declares the capability again and exports the two entry points:

<!-- include: ../../../plugins/org.golpo.gutenberg/src/index.ts typecheck manifest=../../../plugins/org.golpo.gutenberg/manifest.json -->

Read the plugin in four parts.

**The settings.** The plugin reads the user's settings with `host.settings.all()`. The `language` setting restricts the search when the query has no language of its own. The `epubImages` setting chooses the EPUB without images. A setting only changes what the plugin asks for. It never changes the contract.

**The search.** `searchTexts` calls `searchIndex`, which searches the frozen catalogue. It returns 25 items a page, and the page token is the offset of the next page as a string. The last page has no `nextPage`. A token that is not a plain number counts as the first page, so a bad token never breaks the search. Here is the code:

<!-- include: ../../../plugins/org.golpo.gutenberg/src/search.ts typecheck -->

Each item lists all three formats, with a label for the user. The label of the EPUB depends on the setting.

**The download.** `getTextDownload` checks that the id is in the catalogue, then builds the descriptor from the id, the format and the setting. The catalogue states no file size and no checksum, so the plugin leaves out `sizeBytes` and `sha256`. It sets only a `User-Agent` header, which names the plugin. Here is the code that builds the address of a file:

<!-- include: ../../../plugins/org.golpo.gutenberg/src/download.ts typecheck -->

**The failure.** An unknown id, or a format with no address, throws `not-entitled` with the reason `not-found`. The entry file shows it. The next section explains the choice.

### A smaller sample for a live catalogue

Gutenberg's search never leaves the sandbox. A plugin for a live catalogue differs in how it finds items, not in what it returns. This sample keeps a short shelf in memory and shows the search page shape and the paging token. The page runs it on the SDK harness. It calls `searchTexts` for the words `the` on the first page. A page holds two items, so the answer has a `nextPage`:

```ts run capabilities=texts entry=searchTexts
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { TextItem } from '@golpoaudio/plugin-sdk/contracts';

const PAGE_SIZE = 2;

const SHELF: readonly TextItem[] = [
  { id: 'time-machine', title: 'The Time Machine', authors: ['H. G. Wells'], language: 'en', formats: [{ format: 'epub', label: 'EPUB' }, { format: 'txt', label: 'Plain text' }] },
  { id: 'war-of-the-worlds', title: 'The War of the Worlds', authors: ['H. G. Wells'], language: 'en', formats: [{ format: 'mobi' }] },
  { id: 'call-of-the-wild', title: 'The Call of the Wild', authors: ['Jack London'], language: 'en', formats: [{ format: 'epub' }] },
  { id: 'moby-dick', title: 'Moby Dick', authors: ['Herman Melville'], language: 'en', formats: [{ format: 'epub' }] },
];

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['texts'], permissions: { secureStorage: false } },
  {
    async searchTexts(query, page) {
      const wanted = query.text.toLowerCase();
      const hits = SHELF.filter((item) => item.title.toLowerCase().includes(wanted));
      const start = page === null ? 0 : Number(page);
      if (!Number.isInteger(start) || start < 0) throw host.PluginError('network', 'unknown page token');
      const items = hits.slice(start, start + PAGE_SIZE);
      return start + PAGE_SIZE < hits.length ? { items, nextPage: String(start + PAGE_SIZE) } : { items };
    },
    async getTextDownload() {
      throw host.PluginError('not-entitled', 'this sample has no files', { reason: 'not-found' });
    },
  },
);
```

```json input
[{ "text": "the" }, null]
```

```json output
{
  "items": [
    {
      "id": "time-machine",
      "title": "The Time Machine",
      "authors": ["H. G. Wells"],
      "language": "en",
      "formats": [
        { "format": "epub", "label": "EPUB" },
        { "format": "txt", "label": "Plain text" }
      ]
    },
    {
      "id": "war-of-the-worlds",
      "title": "The War of the Worlds",
      "authors": ["H. G. Wells"],
      "language": "en",
      "formats": [{ "format": "mobi" }]
    }
  ],
  "nextPage": "2"
}
```

The next sample is the other entry point. It offers a text in `epub` and `txt` only. The page runs it with the format `mobi`, which the text does not offer. The plugin throws the error that the next section describes:

```ts run capabilities=texts network=texts.example.org entry=getTextDownload
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type { TextFormat } from '@golpoaudio/plugin-sdk/contracts';

const OFFERED: Readonly<Record<string, readonly TextFormat[]>> = { 'moby-dick': ['epub', 'txt'] };

export default definePlugin(
  { apiVersion: '1.0', capabilities: ['texts'], permissions: { network: ['texts.example.org'], secureStorage: false } },
  {
    async searchTexts() {
      return { items: [] };
    },
    async getTextDownload(id, format) {
      if (!OFFERED[id]?.includes(format)) {
        throw host.PluginError('not-entitled', `the text ${id} is not offered as ${format}`, { reason: 'not-found' });
      }
      return { file: { url: `https://texts.example.org/${id}.${format}` }, format };
    },
  },
);
```

```json input
["moby-dick", "mobi"]
```

```json error
{ "code": "not-entitled", "reason": "not-found" }
```

## Error handling

A plugin reports a failure with `throw host.PluginError(code, message, options)`. The host knows five codes. The tables in [errors.md](../reference/errors.md) show what the host does for each.

A texts plugin may set only the reason `not-found`, on `not-entitled`. It never throws `plugin-fault`. For any other failure, pick the nearest of the other codes and put the detail in the message. The host cuts the message to 200 characters and hides secrets in it.

### A format that is not offered

When the text does not offer the requested format, throw `not-entitled` with the reason `not-found`. This is the shared `not-found` wording: it also covers an id that the catalogue no longer lists. The Gutenberg plugin does exactly this. Never answer with another format. The host rejects a descriptor whose `format` differs from the one it asked for, and the user would get a file they did not choose. The conformance check `texts.format-request` tests this.

### All the cases

| What went wrong | Throw | Notes |
| --- | --- | --- |
| The text does not offer the format, or the id is unknown | `not-entitled` with reason `not-found` | The only reason a texts plugin sets. |
| The catalogue answers 429 or 503 | `rate-limited` | Pass `retryAfterSeconds` from the `Retry-After` header. The host honours it, rounds it up and caps it at 3600. |
| The catalogue answers another status that is not 200, or an answer you cannot read | `network` | Put the status in the message. A 5xx is `network` too. |
| A page token that your plugin did not make | `network` | Say in the message that the token is unknown. |
| The catalogue needs a sign-in the user has not made | `auth-required` | Only a plugin with the `account` capability can offer a sign-in. |

After a `rate-limited` answer, the host does not call that entry point again for `retryAfterSeconds`, or for 60 seconds without a value. Until then the host answers the user with `rate-limited` and the reason `back-off` itself. The two entry points back off separately. When the device is offline, the host answers `network` with the reason `offline` itself, and your plugin is not called.

A request that fails inside `host.fetch` rejects with a `network` error that the host made, with a reason such as `timeout`. Let it pass through. Do not catch it and throw a new one, because the reason is useful to the host.

### Errors the host makes of your result

The host checks every descriptor. If it refuses one, the call fails with `plugin-fault` and the reason `invalid-descriptor`. The plugin never sees that error, and it counts toward suspension. These mistakes cause it:

- The `format` of the descriptor differs from the one asked for (`format-mismatch`).
- The descriptor has a `contentKey` that is not `null` (`content-key-not-allowed`).
- The file address is not HTTPS, or its host is not in `permissions.network`.
- A header is one the host owns (`forbidden-header`), or `sizeBytes` is outside 1 to 104857600.
- The descriptor holds a `files` list in place of one `file`.

A search page the host refuses fails with `plugin-fault` and the reason `invalid-output`. A plugin that makes 5 faults within 10 minutes is suspended. Do not throw `plugin-fault` or any value that is not a `host.PluginError`. The host reports both as a fault with the reason `exception`.

### Limits that apply

- A call has 30 seconds of wall-clock time and 2 seconds of CPU time. The Gutenberg plugin searches its own catalogue, so it keeps the search fast: it scans the index with the native string search.
- A search page keeps at most 100 items, and a token is at most 512 characters.
- A title has at most 300 characters. An item has at most 20 authors, and an entry of `formats` has a label of at most 100 characters.
- A text file is at most 100 MiB when you state its size. The host asks for a fresh descriptor at most 3 times.
- A plugin that downloads its catalogue or caches answers keeps `host.storage` under its 1 MiB quota. The Gutenberg plugin uses no storage.

## Testing with the harness

The SDK runs your bundle in the same sandbox as the app, with the network replaced by recorded fixtures. You have two tools. Run them from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs the plugin's own tests. The Gutenberg plugin also runs the conformance suite in a test, with every network route dead. You can run it by hand with `golpo-plugin test --conformance`. It builds the plugin, calls the entry points the way the host does, and judges the answers with the app's own rules. It needs no network. The checks for `texts` are:

| Check | What it holds the plugin to |
| --- | --- |
| `texts.entry-points` | Both entry points are exported. |
| `texts.result-shape` | Each result passes the app's validators. A rejection fails. Data the app would drop is a warning. |
| `texts.error-taxonomy` | Failures are `host.PluginError` with one of the four codes you may throw. A scenario you list in `conformance.json` must give the code you expect. |
| `texts.limits` | No CPU, time, memory or size limit is hit. |
| `texts.paging` | A page token returns the next page, never the same page. |
| `texts.stable-ids` | The same query returns the same ids in the same order. |
| `texts.dropped-items` | The app drops no item or format entry. |
| `texts.format-request` | A format the text does not offer is `not-entitled` with the reason `not-found`. |
| `texts.fresh-descriptor` | A descriptor does not expire before a transfer can start. |
| `texts.rate-limit` | A 429 becomes `rate-limited` with the store's `retryAfterSeconds`. |

The checks need sample data. `conformance.json` beside the manifest holds it: the query, how many pages to follow, which texts and formats to download, and the failures to expect. Without the file the suite uses a generic query. The Gutenberg plugin's file is:

<!-- include: ../../../plugins/org.golpo.gutenberg/conformance.json -->

The `errors` list asks for the id `999999999`, which is not in the catalogue, and expects `not-entitled` with the reason `not-found`. Two checks only run when you give them data. Add `"notOffered": { "id": "...", "format": "..." }` under `texts` to name a text and a format it lacks, so `texts.format-request` has something to test. Add an `errors` entry with a fixture that answers 429, so `texts.rate-limit` can test the mapping. Gutenberg offers every format of every text and makes no request, so its file has neither.

Each `host.fetch` request must have a fixture in `fixtures/`, or the call fails. A plugin that searches a live catalogue records its answers there. The Gutenberg plugin sends no request, so it has no fixtures.

The conformance suite cannot check everything. It judges only the calls that `conformance.json` and the fixtures reach. Write your own tests for the rest.

The Gutenberg plugin has such tests in `test/`. They use `bundlePlugin` and `MockHost` from the SDK, load the bundle in the harness, and call `searchTexts` and `getTextDownload`. They check the search, the paging, the settings, the file addresses and the `not-found` error. Run them in that folder with `npm test`. This repository runs the samples and the structure check of this page in `npm run test:docs -- guides/texts`.

## Common mistakes

- **Treating a text like an audiobook.** A text item has no `availability` and no price. The host drops an item that has one. A `texts` plugin also needs no `account` capability just to list free books.
- **Offering a file with DRM.** The app rejects a protected EPUB or MOBI after the download. Offer only files without DRM.
- **Giving a `contentKey`.** A text download is never encrypted. Any value but `null` rejects the descriptor.
- **Returning another format.** The `format` of the descriptor must equal the one asked for. If you have no file in that format, throw `not-entitled` with the reason `not-found`.
- **Offering a format you cannot serve.** The user picks it, and the download fails. List only the formats you have a file for.
- **Using an upper-case format.** The formats are `epub`, `mobi` and `txt`, in lower case. `EPUB` is refused.
- **Forgetting the file host.** The host refuses a file address on a host that `permissions.network` does not list. It refuses an address that is not HTTPS too.
- **Changing ids.** The same text needs the same id on every call, or the app loses the link between a stored text and its chapters.
- **A page token that never ends.** Leave out `nextPage` on the last page. A token that returns the same page again fails `texts.paging`.
- **Throwing `plugin-fault` or an `Error`.** The host reports it as a fault with the reason `exception`, and it counts toward suspension. Use `network` with the detail in the message.
- **Setting a reason the host drops.** A reason on `rate-limited` or `network` is lost. Only `not-found` is kept for a texts plugin.
- **Waiting for a retry.** The sandbox has no timers. Throw `rate-limited` with `retryAfterSeconds` and return.
- **Refreshing the frozen catalogue.** The Gutenberg plugin is a demonstration with a catalogue that was downloaded once. Do not download it again, and do not copy that habit: a plugin that must stay current asks its own service at search time.
- **Secrets in messages.** The host hides the secrets it knows. Even so, never put a token or a cookie in an error message or a log.
