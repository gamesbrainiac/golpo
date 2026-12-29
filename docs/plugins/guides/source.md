---
title: Source guide
targets: "1.4"
---

# Source guide

This guide shows you how to write a [plugin](glossary.md#plugin) with the `source` [capability](glossary.md#capability). The [manifest](glossary.md#manifest) declares the capability. The capability needs one [entry point](glossary.md#entry-point): `getDownload`.

The guide targets [host API](glossary.md#host-api) 1.4, and marks the parts that need a later version than 1.0. It builds one small plugin, included from `examples/source/`, and explains each part. The example follows two plugins in the repository. `plugins/org.golpo.librivox/` comes with the app and serves free files with no protection. `plugins/org.golpo.mockstore/` is a development-only plugin for a test store, and serves protected files. If you have not made a plugin yet, do [getting-started.md](getting-started.md) first.

The tables below cover the fields you must get right. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md) and [limits.md](../reference/limits.md).

## When to use source

Use `source` when your plugin can hand the host the files of an audiobook. The title can be free or owned by the user. The host downloads the files itself. Your plugin only says where they are and how to read them.

The host calls `getDownload` with the id of one title. You return a [descriptor](glossary.md#descriptor): the list of files, and for protected files the [content key](glossary.md#content-key). The host checks the whole descriptor before it starts any transfer. A problem rejects it, so a transfer never starts from a half-checked answer.

`source` gives files and nothing else. To list titles for the user to find, use the `search` capability, described in [search.md](search.md). A plugin usually declares both, as the LibriVox plugin does. To sign in or to obtain a title, use `account`. The `source` capability never charges anything. Golpo supports no purchase with money, and Golpo does no circumvention of copy protection.

Your plugin never downloads or decrypts a file. Do not fetch the audio bytes in `getDownload`. The host transfers each file, checks it and decrypts it with its own code.

The app's download manager does this work: it checks the descriptor, refreshes it when it expires, transfers the files and decrypts them.

## Entry-point contract

`getDownload` is an exported async function. The host calls one entry point at a time for your plugin. A call has 120 seconds of wall-clock time and 2 seconds of CPU time. See [limits.md](../reference/limits.md) for the rest.

### `getDownload(id)`

The host sends the `id` of a title, as a search result or the details gave it. You return one descriptor. When the user does not own the title, throw `not-entitled`. The host may itself fail the call with a `plugin-fault`. The reason is `invalid-descriptor` for a bad descriptor and `unsupported-cipher` for an unknown content key scheme. You never throw `plugin-fault`.

The descriptor is all or nothing. One bad file rejects every file. The only exception is `chapters`, which the host drops alone.

| Field | Type | Rule |
| --- | --- | --- |
| `files` | list of files | Required. From 1 to 1000 entries. |
| `chapters` | list of chapters | Optional. The same rules as in the details. A bad list is dropped and the descriptor stays. |
| `contentKey` | object | Optional. Leave it out for plain files. See below. |
| `expiresAt` | string | Optional. A time in RFC 3339 form. A wrong type or a date that does not parse rejects the descriptor. A date in the past is accepted. |

Each file is an object:

| Field | Type | Rule |
| --- | --- | --- |
| `url` | string | Required. HTTPS, on the manifest's `permissions.network` list. No two files share a URL. |
| `sizeBytes` | integer | Required. From 1 to 68719476736. With a content key the least size is 1 plus the cipher's tag: 17 for `aes-256-gcm`. All files together stay within the maximum. |
| `mimeType` | string | Required. `type/subtype` in lower case, at most 255 characters. |
| `sha256` | string | Optional. Exactly 64 lower-case hex digits. See the section on checksums. |
| `headers` | object of strings | Optional. At most 16 headers. A name is a token of at most 64 characters, unique when case is ignored. A value is visible ASCII of at most 4096 characters. |
| `iv` | string | Optional. Standard base64 of the cipher's IV length. Allowed only when the content key has `perFile: true`. |

Put a header that the store needs, such as a signed token, in `headers`. The host refuses the names it owns and every name that starts with `proxy-`. It logs the issue `forbidden-header` and rejects the descriptor.

A missing `sizeBytes` is the most common surprise. The host needs the size of every file to plan a transfer. A size that is missing, zero or not an integer rejects the descriptor. Never invent a size.

### One copy of the book

A descriptor describes one copy of one audiobook. The app plays its files one after the other, in the order you give. It does not choose between formats.

Many sources keep an item in several formats, such as one M4B and a folder of MP3 files. Return the files of one format only. Do the same for two qualities of one recording. If you send both, the user gets a book of twice the length, and the download takes twice the space.

- Prefer one M4B file with chapters. Otherwise return the complete set of MP3 files.
- Leave out previews, samples and other titles that share the folder.
- Let the user choose a format or a quality with a setting, when the difference matters.

The app looks for this mistake after the download. When it is certain that a book holds complete copies, it asks the user which copy to keep. It says nothing when it is not certain, so do not rely on it.

### URLs and hosts

Every file URL must use HTTPS and name a host of your manifest's `permissions.network` list. An entry is an exact host name or a wildcard such as `*.example.org`. A wildcard covers exactly one more label. `*.example.org` covers `cdn.example.org` but not `a.cdn.example.org`, and it does not cover `example.org` itself. List a host with and without the wildcard when you need both.

A URL on another host rejects the descriptor with the issue `url-not-allowed`. The host also follows redirects, at most 5. It checks each hop against the same list, so a redirect must stay on declared hosts. A file link that redirects to a mirror needs the mirror in the manifest. The LibriVox manifest lists `archive.org`, `*.archive.org`, `*.us.archive.org` and `*.ca.archive.org` for this reason. The `headers` of a file go only to the first host, never to the host that a redirect names.

Some services hand out links on servers that you cannot list in advance. Then add `"*"` to `permissions.network` and declare `apiVersion` `1.3`. Every public host is then allowed, for the first URL and for redirects. HTTPS, port 443 and the address checks still apply. The user reads "Can contact any website" before the install, so list the hosts instead when you know them. The [security guide](security.md#contact-any-website) has an example and the rules that remain.

### Content keys

A content key tells the host how to decrypt the files. Set it only when the store encrypts them. The host decrypts with its own code. These schemes exist, and the names are case-sensitive:

| `scheme` | Key length | IV length | Tag |
| --- | --- | --- | --- |
| `aes-128-ctr` | 16 bytes | 16 bytes | none |
| `aes-256-ctr` | 32 bytes | 16 bytes | none |
| `aes-256-gcm` | 32 bytes | 12 bytes | 16 bytes |

Use `aes-256-ctr` for protected files. It is the recommended scheme. Use `aes-256-gcm` only for small files. The host refuses any `aes-256-gcm` file over 512 MiB (536870912 bytes), and it checks each file on its own. The host decrypts GCM slowly on the device, at roughly a megabyte per second or less, so a 300 MB file can take several minutes. The 512 MiB limit does not apply to CTR files.

The content key is an object:

| Field | Type | Rule |
| --- | --- | --- |
| `scheme` | string | Required. One of the three schemes above. |
| `key` | string | Required. Standard base64 with `+`, `/` and `=` padding, in its canonical form, of exactly the key length. |
| `iv` | string | Required unless `perFile` is `true`. Standard base64 of exactly the IV length. Every file then uses this one IV. |
| `perFile` | boolean | Optional. When `true`, each file carries its own `iv`, and `contentKey.iv` must be absent. |

The IV rule runs in two directions. With `perFile: true` every file must have an `iv` and the content key must have none. Without it the content key must have an `iv` and no file may have one. Either mistake rejects the descriptor.

Use one IV for each file when you can. A counter mode such as CTR must never use the same key and IV for two different files. Two files with the same IV leak the difference between their plain texts. The example uses `perFile: true`.

A scheme that is missing, is not a string or is not in the table fails the call with `plugin-fault` and the reason `unsupported-cipher`. Any other problem with the key, such as a wrong length, fails it with `invalid-descriptor`. The key and the IVs are registered as secrets in the host, so they never appear in the log. Do not log them yourself and do not put them in an error message.

### Expiry and renewal

`expiresAt` is the time when the descriptor needs a refresh. Store links are often signed and valid for a short time. Set `expiresAt` to the time when the first of them stops working.

When `expiresAt` is within 60 seconds of the start of a transfer, the host asks the plugin for a fresh descriptor. It calls `getDownload` again with the same id, and uses the new answer. Leave `expiresAt` out when your links never expire. The host then keeps the descriptor.

So every call must return links that work now. Do not cache a descriptor, a licence or a signed link between calls, in `host.storage` or in a variable. A cached answer after `expiresAt` makes the host loop on a stale link. The key and IVs of a purchase can stay the same across calls. Only the signed addresses change.

The host does not wait or retry for you. The [sandbox](glossary.md#sandbox) has no timers, and the host does not space calls.

### Keys the user types

A source plugin may need a key that the user owns, such as an API key of a download service. Declare it as a `secret` setting and read it with `host.settings.secret(key)`. This needs `apiVersion` 1.1 or later. [security.md](security.md) says when to use a `secret` setting and what the host keeps out of logs and backups.

A service may want the key in the address of a file, as a `token` in the query. The host then narrows the allowed hosts of that one file:

- The host looks for each registered secret in the file URL. It reads the URL as written, with one round of percent-decoding, and in the encoded forms that log redaction hides.
- When the URL holds a secret, the file may go only to hosts under the URL's own registrable domain. A redirect to another host is refused before any request, and the download fails with `unsafe-link`.
- The host does not recognise a key that is percent-encoded twice, hashed or split. Such a URL keeps the full list.
- The host keeps these URLs in memory, and on Android in an encrypted request store that it deletes when the transfer ends. It never writes them to a log, a backup or the downloads tables.

List every download host in `permissions.network`, because the host refuses a file on any other host. Use `"*"` when the service picks hosts that you cannot list. A wildcard still covers exactly one label. The LibriVox plugin does both. It names the hosts it uses itself, and it uses `"*"` only for a link that TorBox or Premiumize has just handed out.

### Waiting for the source

Some sources must prepare the files first. A download service may need minutes to fetch a title. The sandbox has no timers, so do not wait inside `getDownload`. Throw `rate-limited` with `retryAfterSeconds` and return.

The app shows "Preparing download" in the Downloads tab and on the book screen, and calls `getDownload` again by itself:

- The wait before each call is `retryAfterSeconds`, held between 10 and 120 seconds.
- The app stops after 30 minutes. It then shows "This is taking longer than usual" with "Try again", "Plugin settings" and "Remove".
- The app keeps the waiting download across a restart and asks again once when it opens. The plugin must not start a second transfer then. Store the id of the prepared item in `host.storage`, so that the next call only reads its status. That id is not a secret.
- The user can cancel while the app shows "Preparing download". The app then makes no more calls and removes its entry. It does not delete anything at the source.
- The app polls only while it runs. When the process is gone, the source keeps preparing and the app catches up when it opens.

### Telling the user where the files are

Since API 1.2 a `rate-limited` error of `getDownload` may carry a `preparing` detail. The app then shows lines such as "Sent to Example Service. Preparing: 42%" under "Preparing download". The detail is optional. Without it the app shows "{plugin} is preparing this download."

```ts typecheck manifest=../examples/preparing/manifest.json
export async function getDownload(): Promise<never> {
  throw host.PluginError('rate-limited', 'The service is still fetching the files', {
    retryAfterSeconds: 30,
    preparing: { provider: 'Example Service', progress: 0.42, stage: 'fetching' },
  });
}
```

Every member is optional and advisory. The host keeps a member only when it passes its rule. A member that fails is dropped without an error, a fault or a strike, and the rest of the detail stays.

| Member | The host keeps it when | Why |
| --- | --- | --- |
| `provider` | After trimming it has at most 40 characters of one line, with no control, bidi or zero-width character. The secret redaction leaves it unchanged. It equals, character for character, the `label` of an option of one of your own `enum` settings. | The listener has already seen that label in Plugin settings. A plugin cannot show free text such as a phone number as host text. |
| `progress` | It is a finite number from 0 to 1. | The app shows `floor(progress × 100)` percent, never above 99 while it is preparing. NaN, negative values and values above 1 mean unknown. The host does not clamp them. |
| `stage` | It is `queued`, `fetching` or `finalising`. | The three words choose a fixed sentence when there is no progress, such as "Waiting in its queue." or "Almost ready." With `queued`, a `progress` above 0 has its own meaning, see below. |

Send `queued` with a `progress` above 0 for one case only. The service has a part of the files, and it has stopped because nobody shares the rest at the moment. The app then shows "Sent to Example Service. Stopped at 93%: nobody is sharing the rest of the files right now." Send no `progress` with `queued` for any other wait. When the percent stays the same for 5 minutes, the app also shows a "Plugin settings" button beside Cancel. This holds at every stage. The user can then choose another source. The app keeps asking, and it never changes a setting by itself.

The host honours the detail only on a `getDownload` answer of `rate-limited` that also has `retryAfterSeconds`. It ignores it on every other code and entry point, and drops it for a plugin that declares an API version before 1.2. The detail never reaches a notification or a log, and the app shows it only inside its own sentences, as plain text. The plugin's message is never shown. Never put a key or a link in it.

A plugin without the `account` capability cannot send the user to a sign-in page. When `getDownload` throws `auth-required` or `not-entitled`, the host offers "Plugin settings" and, for `not-entitled`, "Try again". "Plugin settings" opens the plugin's own screen, where the user can change a setting or a key.

### A refreshed link on another domain

When the host asks for a fresh descriptor, it requires the same files in the same order with the same sizes. Suppose a refreshed link for a file moves to a different registrable domain. The host then discards that file's partial bytes and starts it again from byte 0. It never joins one file from two servers. Files that are already complete stay.

One gap remains. Change the route and then restart the app, and a partial file may resume from bytes of the earlier source. The host stores no links. The size check at the end still applies.

## Checksums

`sha256` is the SHA-256 of the file as the server sends it, in lower-case hex. For a protected file that means the encrypted bytes. The host uses it to check the file it downloaded.

Pass the digest on when your source gives a SHA-256. Convert upper-case hex to lower case first, because the host rejects other forms. Omit `sha256` when the source offers none, or a different hash. The host then checks the size and no digest. The LibriVox plugin does this: the Internet Archive lists MD5 and SHA-1 only, so it sets no `sha256`. Without a digest, a server that sends other bytes of the same length is not detected. Never compute a digest of a file you did not read, and never set a made-up value. A wrong digest makes a good download fail.

## Worked example

The example plugin serves a sample store at `shop.example.org`. The store gives each owned title a licence: the files, a key and an expiry. The files live on `cdn.example.org`. The example lives in `docs/plugins/examples/source/` in the [Golpo repository](https://github.com/gamesbrainiac/golpo) and has its own manifest, fixtures, conformance file and tests:

```text
examples/source/
  manifest.json
  package.json
  tsconfig.json
  conformance.json
  fixtures/store.json
  src/index.ts
  src/golpo-grants.d.ts
  test/source.test.ts
```

The example is one file against a fictional store with fixtures only. The two plugins in the repository do more. LibriVox pairs the recording's sections with archive files from two sources and has no key. The mock store plugin also reads a quality setting, signs requests with a token and builds chapter titles from the public title. Read `plugins/org.golpo.librivox/src/download.ts` and `plugins/org.golpo.mockstore/src/download.ts` after this guide.

The manifest declares the capability and the two network hosts the plugin may reach:

<!-- include: ../examples/source/manifest.json -->

`src/golpo-grants.d.ts` repeats what the manifest grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other. Here is the whole plugin. The page runs it on the SDK harness. It calls `getDownload` for the title `dracula`. The store's licence comes from `fixtures/store.json`, and the network is never used. The call and its result follow the code:

<!-- include: ../examples/source/src/index.ts run entry=getDownload manifest=../examples/source/manifest.json fixtures=../examples/source/fixtures -->

```json input
["dracula"]
```

```json output
{
  "files": [
    {
      "url": "https://cdn.example.org/f/dracula/1.bin?sig=abc0&exp=4070908800",
      "sizeBytes": 1048576,
      "mimeType": "audio/mpeg",
      "iv": "TYU3YgYet1ZZXVlgqhuVqQ==",
      "sha256": "3debbd98a7e698ba6fcb03dd81923e9deaefa5c7ee6a5ad207aefc6899ec2a33"
    },
    {
      "url": "https://cdn.example.org/f/dracula/2.bin?sig=abc1&exp=4070908800",
      "sizeBytes": 2097152,
      "mimeType": "audio/mpeg",
      "iv": "9oaNCMAM4CK2vkKrt4gMzQ==",
      "sha256": "42c4223c63444461059d243e2d949fcb7701bafcdabb4ca86542ba78b5069eb2"
    },
    {
      "url": "https://cdn.example.org/f/dracula/3.bin?sig=abc2&exp=4070908800",
      "sizeBytes": 524288,
      "mimeType": "audio/mpeg",
      "iv": "kstuxktBMJlALd4CWt2coQ=="
    }
  ],
  "chapters": [
    { "title": "Chapter 1", "durationSeconds": 900 },
    { "title": "Chapter 2", "durationSeconds": 1800 },
    { "title": "Chapter 3", "durationSeconds": 450 }
  ],
  "contentKey": {
    "scheme": "aes-256-ctr",
    "key": "0KDs/Rd5a3GJSeGO/ByrAInIy7fi7+6lZ85m/xm2Dhs=",
    "perFile": true
  },
  "expiresAt": "2099-01-01T00:00:00.000Z"
}
```

The key in the fixture is a random test value. A real key never appears in a page or a repository. Read the plugin in six parts.

**The id.** The plugin rejects an id with odd characters before it sends a request. An id that the store cannot know is a title that does not exist: `not-entitled` with the reason `not-found`. The id is also encoded in the address.

**The licence.** One request asks the store for the licence of the title. The store names its fields its own way, such as `bytes` and `digest`. `mapFile` turns each store file into a descriptor file. It keeps the order of the store and passes the size, the type, the address and the IV through.

**The content key.** The licence names the scheme `aes-256-ctr` and gives one key. The plugin checks that the key is canonical base64 of 32 bytes, and that each IV is canonical base64 of 16 bytes. It sets `perFile: true` and puts the IV on each file. It copies the key into the descriptor and nowhere else: not into the log, not into a message and not into storage. The host rejects a wrong key too, but a check in the plugin gives a clearer failure.

**The checksum.** `mapFile` passes `sha256` on for the files that have a digest and leaves the field out for the others. The third file in the fixture has none, so its entry has no `sha256` key.

**The expiry.** The plugin passes the store's expiry as `expiresAt`, written as a canonical RFC 3339 time. It caches nothing, so a call after the expiry reads a new licence with new signed addresses.

**The chapters.** The plugin builds one chapter for each file from the store's titles and durations. When any title is missing, it leaves out `chapters`. The host would only drop a bad list, but there is no reason to send one.

## Error handling

A plugin reports a failure with `throw host.PluginError(code, message, options)`. The host knows five codes. The tables in [errors.md](../reference/errors.md) show what the host does for each.

A source plugin may set only the reasons `cancelled` and `not-found`. It never throws `plugin-fault`. For any other failure, pick the nearest of the other codes and put the detail in the message. The host cuts the message to 200 characters and hides secrets in it.

| What went wrong | Throw | Notes |
| --- | --- | --- |
| The user does not own the title | `not-entitled` | Set no reason. With an `account` plugin the host then offers to obtain the title. |
| The store does not know the title | `not-entitled` with the reason `not-found` | The example does this for a 404 and for an id it cannot send. |
| A file has no usable size, or the title has no complete set of files | `not-entitled` | Set no reason. The LibriVox plugin does this for a recording with a file of unknown size, and for an incomplete recording. Say what is missing in the message. |
| The session of the user has ended | `auth-required` | Only a plugin with the `account` capability can offer a sign-in. |
| The store answers 429 | `rate-limited` | Pass `retryAfterSeconds` from the `Retry-After` header. The host honours it and caps it at 3600. The example uses 60 when the header is missing. |
| The store answers 5xx, another status that is not 200, or a licence you cannot read | `network` | Put the status or the field name in the message. Never put a key, a token or a signed query string in it. |

LibriVox uses `not-entitled` for a recording that cannot be downloaded in full, and not `network`, because the state lasts. The host does not retry a lasting state as it retries a transient failure. A failure of `host.fetch` itself rejects with a `network` error that the host made, with a reason such as `offline` or `timeout`. Let it pass through.

Do not throw `plugin-fault` or a value that is not a `host.PluginError`. The host reports both as a fault with the reason `exception`. A plugin that makes 5 faults within 10 minutes is suspended.

The host can still fail your call. If your descriptor breaks a rule, the host fails the call with `plugin-fault` and the reason `invalid-descriptor`. If the scheme is unknown, the reason is `unsupported-cipher`. These two are your bugs to fix. The log of the plugin names the field. Look in [troubleshooting.md](troubleshooting.md) for both reasons.

## Testing with the harness

The SDK runs your bundle in the same sandbox as the app, with the network replaced by recorded fixtures. You have two tools. Run them from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs `golpo-plugin test --conformance`. It builds the plugin, calls the entry point the way the host does, and judges the answers with the app's own rules. It needs no network. The checks for `source` are:

| Check | What it holds the plugin to |
| --- | --- |
| `source.entry-points` | `getDownload` is exported. |
| `source.result-shape` | The descriptor passes the app's validators for files, headers, sizes, digests, the content key and `expiresAt`. A rejection fails. Data the app would drop is a warning. |
| `source.error-taxonomy` | Failures are `host.PluginError` with one of the four codes you may throw. A scenario you list in `conformance.json` must give the code you expect. |
| `source.limits` | No CPU, time, memory or size limit is hit. |
| `source.fresh-descriptor` | `expiresAt` is not within 60 seconds of the clock of the harness. Such a descriptor is a warning, because the app would ask again before every transfer. |

The checks need sample data. `conformance.json` beside the manifest holds it: the id to download and the failures to expect. Without the file the suite uses the id `conformance-book`. The example's file is:

<!-- include: ../examples/source/conformance.json -->

It downloads the title `dracula`. It then expects five failures: a title the account does not own, an unknown title, a file with no size, a 429 and a 500. Each `host.fetch` request must have a fixture in `fixtures/`, or the call fails. The fixtures also include a key of the wrong length, which only the tests use.

The conformance suite cannot check everything. It does not run a download. It cannot see whether a SHA-256 is right, whether the key opens the file or whether a link works when the host uses it. It cannot check that you cache nothing or that you never log the key. Write your own tests for the rest.

The example has such tests in `test/source.test.ts`. They use `bundlePlugin`, `MockHost` and `MockClock` from the SDK, load the bundle in the harness, and call `getDownload` with the fixtures. The content key tests check the scheme, the 32-byte key, the 16-byte IV of each file and that no key reaches the log. Other tests check the checksum rule, that every call asks the store again, and each error. Copy the pattern for your own plugin: add `vitest` to your project and run `npx vitest run`.

## Common mistakes

- **Leaving out `sizeBytes`.** The host rejects the descriptor. If the source does not know the size, say `not-entitled` with the detail in the message, as LibriVox does. Never invent a size.
- **A file URL on another host.** The host rejects it with `url-not-allowed`. Check every file host and every redirect target against `permissions.network`.
- **Expecting a wildcard to cover two labels.** `*.example.org` covers `cdn.example.org`. It does not cover `a.cdn.example.org` or `example.org`.
- **Forgetting a redirect host.** The first link may be on a declared host while the file lives on a mirror. Declare the mirror.
- **A made-up or upper-case `sha256`.** The host wants 64 lower-case hex digits and checks the file against them. Omit the field when you have no real digest.
- **Hashing the wrong bytes.** The digest covers the file as served. For a protected file those are the encrypted bytes.
- **A key or IV of the wrong length.** The lengths are 16 or 32 bytes for the key and 12 or 16 for the IV. The text must be canonical base64 with padding.
- **Mixing the IV forms.** With `perFile: true` each file has an `iv` and the content key has none. Without it the content key has the `iv` and no file has one.
- **Sharing one IV between files in CTR mode.** Use `perFile: true` and a new IV for each file.
- **Logging or returning the key.** Do not write it to the log, a message or `host.storage`. The host registers the key as a secret and hides it in the log, but you must not rely on that.
- **Caching a descriptor.** The links expire. Ask the store on every call, so a call after `expiresAt` gets new ones.
- **A far-past `expiresAt`.** A date in the past is accepted, but the host then asks again before every transfer. Use the real expiry of the first link.
- **Setting a forbidden header.** The names the host owns and every `proxy-*` name are refused. Put a signed token in the URL or in a header with another name.
- **Throwing `plugin-fault` or an `Error`.** The host reports it as a fault with the reason `exception`, and it counts toward suspension. Use `network` or `not-entitled` with the detail in the message.
- **Sending a partial descriptor.** One missing file means the book is incomplete. Fail the whole call. Do not return the files you have.
- **Sending every format an item has.** The app joins all files of a descriptor into one book. An M4B and an MP3 set of the same recording become a book of twice the length. Return one copy, see [One copy of the book](#one-copy-of-the-book).
- **Treating a 4xx or 5xx as success.** `host.fetch` resolves for every HTTP answer. Check `response.status` before you read the body.
- **Waiting for a retry.** The sandbox has no timers. Throw `rate-limited` with `retryAfterSeconds` and return.
- **Putting a key in a log, a message or `host.storage`.** Read it with `host.settings.secret` when you need it, and do not copy it anywhere.
- **Waiting inside `getDownload` for a slow source.** Throw `rate-limited` with `retryAfterSeconds` and let the app ask again.
- **Forgetting the domain.** A request needs the host in `permissions.network` and the grant in `src/golpo-grants.d.ts`. Without them `host.fetch` fails or does not exist.
