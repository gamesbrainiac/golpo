---
title: Progress-sync guide
targets: "1.2"
---

# Progress-sync guide

This guide shows you how to write a [plugin](glossary.md#plugin) with the `progress-sync` [capability](glossary.md#capability). The [manifest](glossary.md#manifest) declares the capability. The capability needs two [entry points](glossary.md#entry-point): `pushProgress` and `pullProgress`.

The guide targets [host API](glossary.md#host-api) 1.1. It builds one small plugin, included from `examples/progress-sync/`, and explains each part. If you have not made a plugin yet, do [getting-started.md](getting-started.md) first.

The tables below cover the fields you must get right. For every field and limit, see [entry-points.md](../reference/entry-points.md), [errors.md](../reference/errors.md) and [limits.md](../reference/limits.md).

## When to use progress-sync

Use `progress-sync` when a service keeps the user's reading positions and your plugin can store and fetch them. The user then picks up a book on a second device where they stopped on the first.

The host pushes positions to your plugin and pulls positions from it. The plugin only moves data between the host and the service. It does not decide which position is right. The host settles every conflict itself.

The host sends your plugin only the books the user acquired through it. A book from another plugin or from the device never reaches you. The `bookId` of an entry is the id your plugin gave the book in `search`.

A plugin that declares `progress-sync` must export both entry points. The types and the conformance suite refuse a plugin that leaves one out.

### What the app does today

The host contains a sync service. It chooses what to push, calls `pullProgress` and `pushProgress`, applies the conflict rules below and defers work while the device is offline. The host package tests it.

The app does not run that service yet. The library does not yet store the plugin's id of a book or the time a position last changed. The scenarios `Only the plugin's own books are pushed` and `Offline sync deferred` of the host API feature are still deferred to task PLG-414. The code also does not yet say when a sync is due. This guide describes the behaviour the service has, so your plugin is ready when the app wires it up.

## Entry-point contract

Both entry points are exported async functions. The host calls one at a time for your plugin. A call has 30 seconds of wall-clock time and 2 seconds of CPU time. See [limits.md](../reference/limits.md) for the rest.

### `pushProgress(entries)`

The host sends one argument, a list of entries. It has 1 to 1000 entries. The host never calls the plugin with an empty list. It never repeats a `bookId` within one call. If more than 1000 books are waiting, the host sends them in several calls.

Each entry has these fields:

| Field | Type | What it holds |
| --- | --- | --- |
| `bookId` | string | An opaque id, the one `search` returned for the book. |
| `positionSeconds` | number | Where the user stopped, from 0 to 31536000. It can have a fraction. |
| `finished` | boolean | Whether the user finished the book. |
| `updatedAt` | string | When the position last changed, as UTC text such as `2026-12-15T10:30:00.000Z`. |

You return a push result:

| Field | Type | Rule |
| --- | --- | --- |
| `accepted` | integer | Required. From 0 up to the number of entries pushed. A larger number rejects the whole result as a plugin fault with the reason `invalid-output`. |

The host marks a batch as synced only when `accepted` equals the number of entries it sent. A smaller number records nothing, because the result does not say which entries the service took. The host offers the whole batch again at the next sync. Count an entry as accepted when the service holds it, or already holds a newer one for the same book.

### `pullProgress(since)`

The host sends one argument, `since`. It is `null` when the host wants every entry, as on the first sync. Otherwise it is the UTC text of the time after which the host wants entries. Its year is from 1000 to 2999.

You return a list of entries with the fields of the table above. The list can be empty. A result that is not a list rejects the whole result. These rules apply to each entry:

| Field | Rule | A bad value |
| --- | --- | --- |
| `bookId` | A valid opaque id. | The entry is dropped. |
| `positionSeconds` | A finite number from 0 to 31536000. | The entry is dropped. |
| `finished` | A boolean. It is required. | The entry is dropped. |
| `updatedAt` | RFC 3339 text with `Z` or an offset, at most 40 characters, year 1000 to 2999. | The entry is dropped. |

The host also drops an entry whose `updatedAt` is more than one day ahead of its clock. A repeated `bookId` drops the later entry. The host keeps at most 1000 entries from one call. A drop is logged and is not a fault.

Return the entries with the oldest `updatedAt` first. The host moves its `since` mark to the latest `updatedAt` among the entries it kept. If you return more than 1000 entries and the newest come first, the host keeps those and never asks for the older ones. A full list of 1000 entries makes the host call again with the new mark, up to 20 times in one sync.

## Conflicts and offline behaviour

### Who settles a conflict

The host does. A sync first pulls and then pushes, so a newer remote position lands before the host offers local ones. For each pulled entry of a book the user owns through your plugin:

- The entry wins only if its `updatedAt` is strictly later than the local time of the position. A tie or an older entry leaves the local position alone.
- A book the user never played has no local time, so any remote entry wins.
- A winning entry replaces the position and the finished state together. The host never mixes the two.
- An entry for a book that is not the plugin's own is ignored.

After a win the host stamps the local position with the remote `updatedAt`. This is why a plugin must store the `updatedAt` it receives and return it unchanged. A service that replaces it with its own clock makes the same position look new on every pull, and the position bounces between the devices.

The host then pushes the books that changed since the last time both sides agreed. The service should keep the newer entry when it already holds one for a book. It must not fail the call for that.

### Offline and rate limits

The host checks the connection before it calls your plugin. When the device is offline it does not call the plugin. It keeps everything pending and marks the plugin as deferred. It tries again when connectivity returns. A call that fails with a `network` error has the same effect, so the sync is deferred and nothing is lost. The host code does this today. The app does not yet run it, as the section "What the app does today" says.

After a `rate-limited` error the host does not call the plugin again until `retryAfterSeconds` has passed. Without a value it waits 60 seconds. Other errors leave the pending state alone, and the sync tries again later.

There is no queue to write in your plugin. The host keeps what is pending. Your plugin only has to fail with the right code.

## Worked example

The example plugin keeps positions with a sample sync service at `sync.example.org`. It lives in `examples/progress-sync/` and has its own manifest, fixtures, conformance file and tests:

```text
examples/progress-sync/
  manifest.json
  package.json
  tsconfig.json
  conformance.json
  fixtures/service.json
  src/index.ts
  src/golpo-grants.d.ts
  test/progress-sync.test.ts
```

The manifest declares the capability and the one network domain the plugin may reach:

<!-- include: ../examples/progress-sync/manifest.json -->

The sample service needs no sign-in, so the manifest asks for no secure storage. A service that needs a token belongs with the `account` capability, which owns the sign-in and the storage of the token. `src/golpo-grants.d.ts` repeats what the manifest grants, as `golpo-plugin init` writes it. `definePlugin` checks the two against each other.

Here is the whole plugin. The page runs it on the SDK harness. It calls `pullProgress` with `null`. The sample service's answer comes from `fixtures/service.json`, and the network is never used. The call and its result follow the code:

<!-- include: ../examples/progress-sync/src/index.ts run entry=pullProgress manifest=../examples/progress-sync/manifest.json fixtures=../examples/progress-sync/fixtures -->

```json input
[null]
```

```json output
[
  {
    "bookId": "dune",
    "positionSeconds": 600,
    "finished": false,
    "updatedAt": "2025-12-17T19:33:20.000Z"
  },
  {
    "bookId": "emma",
    "positionSeconds": 40000,
    "finished": true,
    "updatedAt": "2025-12-30T13:06:40.000Z"
  }
]
```

The fixture holds a third item with a negative position. The plugin leaves it out. Read the plugin in four parts.

**The mapping.** The service counts time in seconds since 1970 and calls a book `book`. `toServiceItem` and `toEntry` convert both ways. `toEntry` returns nothing for an item the host would drop anyway. It checks the time before it calls `toISOString`, because that call throws a `RangeError` for a bad date, and an exception is a plugin fault.

**The push.** `pushProgress` sends all entries in one `PUT` request. The service answers with the number it stored. The plugin returns that number, capped at the number of entries, so the result is always valid. The comment in the code explains why a skipped older entry still counts as stored.

**The pull.** `pullProgress` asks for everything when `since` is `null`, and otherwise passes `since` in the query, encoded. The sample service returns the items oldest first.

**The failures.** `fail` turns an answer that is not HTTP 200 into one of the error codes. The next section explains the choices.

### Paging a large pull

The sample service never has more than a few entries. A service with many entries needs a bound. This sample keeps the oldest 1000 entries after `since`, as the section on the entry-point contract asks:

```ts typecheck manifest=../examples/progress-sync/manifest.json
import type { ProgressEntry } from '@golpoaudio/plugin-sdk';

const MAX_ENTRIES = 1000;

export function oldestFirst(entries: readonly ProgressEntry[]): ProgressEntry[] {
  const byTime = (a: ProgressEntry, b: ProgressEntry): number => Date.parse(a.updatedAt) - Date.parse(b.updatedAt);
  return [...entries].sort(byTime).slice(0, MAX_ENTRIES);
}
```

The host then calls `pullProgress` again with the latest time it saw, so the rest follows in the next call.

## Error handling

A plugin reports a failure with `throw host.PluginError(code, message, options)`. The host knows five codes. The tables in [errors.md](../reference/errors.md) show what the host does for each.

A progress-sync plugin may set only the reasons `cancelled` and `not-found`. It never throws `plugin-fault`. For any other failure, pick the nearest of the other codes and put the detail in the message. The host cuts the message to 200 characters and hides secrets in it.

| What went wrong | Throw | What the sync does |
| --- | --- | --- |
| The service answers 429 or 503 | `rate-limited` | Passes `retryAfterSeconds` from the `Retry-After` header. The host waits that long, or 60 seconds without a value, and calls nothing meanwhile. |
| The service answers another status that is not 200, or an answer you cannot read | `network` | Puts the status in the message. The host defers the sync and keeps everything pending. |
| The service needs a sign-in the user has not made | `auth-required` | The sync stops with a failure and keeps the pending state. Only a plugin with the `account` capability can offer a sign-in. |
| The service does not know a book | none | Do not fail the call. Leave the book out of a pull. In a push, decide whether to count it as accepted. |

A request that fails inside `host.fetch` rejects with a `network` error that the host made, with a reason such as `offline` or `timeout`. Let it pass through. Do not catch it and throw a new one, because the reason is useful to the host.

An entry that the service does not know must not make the whole call fail. A call that always fails blocks the sync of every other book. If you never count such an entry as accepted, the host offers the same batch at every sync.

Do not throw `plugin-fault` or any value that is not a `host.PluginError`. The host reports both as a fault with the reason `exception`. A plugin that makes 5 faults within 10 minutes is suspended.

A reason you set on `rate-limited` or `network` is dropped. A retry hint on any code except `rate-limited` is ignored.

The [sandbox](glossary.md#sandbox) has no timers, and the host does not space your calls. A plugin cannot wait and try again. Send one request per call, as the example does, and let the host decide when to sync again.

## Testing with the harness

The SDK runs your bundle in the same sandbox as the app, with the network replaced by recorded fixtures. Run these commands from the plugin folder:

```sh
npm run validate
npm run build
npm test
```

`npm test` runs `golpo-plugin test --conformance`. It builds the plugin, calls the entry points the way the host does, and judges the answers with the app's own rules. It needs no network. The checks for `progress-sync` are:

| Check | What it holds the plugin to |
| --- | --- |
| `progress-sync.entry-points` | Both entry points are exported. |
| `progress-sync.result-shape` | The push result has an `accepted` number that is not larger than the entries pushed. Each pulled list passes the app's validators. A rejection fails. Data the app would drop is a warning. |
| `progress-sync.error-taxonomy` | Failures are `host.PluginError` with one of the four codes you may throw. A scenario you list in `conformance.json` must give the code you expect. |
| `progress-sync.limits` | No CPU, time, memory or size limit is hit. |

The suite makes three calls on its own. It pushes the entries named in `conformance.json`, pulls everything with `null`, and pulls with a `since` one day before the mock clock. The mock clock starts at 2026-01-01T00:00:00Z. The suite has no check for conflicts, the order of entries or offline behaviour, because the host decides those.

The checks need sample data. `conformance.json` beside the manifest holds it: the entries to push and the failures to expect. Without the file the suite pushes one generic entry. The example's file is:

<!-- include: ../examples/progress-sync/conformance.json -->

Each `host.fetch` request must have a fixture in `fixtures/`, or the call fails. The request body of a fixture must match, so the entries in `conformance.json` need an explicit `updatedAt`. The file `fixtures/service.json` answers every request of the conformance file. It includes a 429 with `Retry-After: 30` for a pull, and a 500 for the push of the book `broken`.

The conformance suite judges only the calls that `conformance.json` and the fixtures reach. Write your own tests for the rest.

The example has such tests in `test/progress-sync.test.ts`. They use `bundlePlugin` and `MockHost` from the SDK, load the bundle in the harness and call both entry points with the fixtures. They check the mapping in both directions, the encoded `since`, the dropped item, the retry hint and the `offline` failure of `host.fetch`. Run them with `npx vitest run`. This repository runs them in `npm run test:docs -- guides/progress-sync`, together with the samples and the structure check of this page.

## Common mistakes

- **Throwing `plugin-fault` or an `Error`.** The host reports it as a fault with the reason `exception`, and it counts toward suspension. Use `network` with the detail in the message.
- **Passing a bad date to `toISOString`.** It throws a `RangeError`, which is a fault. Check the time first and leave out the item.
- **Stamping your own time.** Store and return the `updatedAt` the host gave you. A time from the service's clock makes old positions look new.
- **Returning the newest entries first.** Past 1000 matches, the host keeps the first 1000 and moves on from their latest. Return the oldest first.
- **Claiming more than was pushed.** An `accepted` larger than the number of entries rejects the result as a plugin fault with the reason `invalid-output`.
- **Counting only the entries the service changed.** A batch counted as partly accepted records nothing, and the host offers it again. Count an entry the service already holds in a newer form.
- **Failing on an unknown book.** One failing entry blocks the whole batch. Leave it out of a pull, and decide how to count it in a push.
- **Treating a 4xx or 5xx as success.** `host.fetch` resolves for every HTTP answer. Check `response.status` before you read the body.
- **Waiting for a retry.** The sandbox has no timers. Throw `rate-limited` with `retryAfterSeconds` and return.
- **Resolving conflicts in the plugin.** The host compares `updatedAt` itself. The plugin passes data through and keeps the newer entry when the service already has one.
- **Forgetting the domain.** A request needs the host in `permissions.network` and the grant in `src/golpo-grants.d.ts`. Without them `host.fetch` fails or does not exist.
- **Secrets in messages.** The host hides the secrets it knows. Even so, never put a token or a cookie in an error message or a log.
