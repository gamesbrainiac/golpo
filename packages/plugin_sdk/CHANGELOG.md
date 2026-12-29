# Changelog

All notable changes to `@golpoaudio/plugin-sdk`. The package version and the host API version are two different numbers: this file says which host API each release targets.

## 0.3.0 (host API 1.4)

Version 0.2.2 targeted host API 1.3. Version 0.3.0 targets host API 1.4.

### New: tags on a search result

A plugin may now give an item short tags of its own, such as `M4B` or `MP3`. The app shows them beside its own badges, in another style, and a screen reader reads them.

To use it, set `"apiVersion": "1.4"` in `manifest.json` and return `tags` on the items of `search`: `tags: ['M4B']`.

- At most 3 tags for each item and at most 16 characters in each, one line of plain text.
- A tag that is empty, too long or a repeat (ignoring case) is dropped. So is one that reads like a badge of the app (`Play`, `Owned`, `In library`, `In your library`, `Free`, `Free text`, anything with `credit`) or names a price or a currency. A tag is never cut, and the item always stays.
- The activity log says why a tag was dropped, in one warning for the whole answer. `golpo-plugin test --conformance` warns with the same reasons. The new reasons are `reserved-tag`, `price-tag`, `duplicate-tag` and `needs-newer-api`.
- `BookItem` in the types has the optional `tags`. The new limits are `maxItemTags` (3) and `itemTagMaxLength` (16).
- `tags` is optional. A plugin that declares `1.3` or lower keeps working unchanged, and its `tags`, if it sends any, are dropped.
- An app that supports only host API 1.3 or older refuses a plugin that declares `1.4`. Raise `apiVersion` only when you use tags.

The search guide has the new section "Tags on an item".

### Changed for every plugin: no sign-in during a purchase

This is a security fix. It applies to every plugin with the `account` capability, whatever `apiVersion` it declares. Older versions of the app still open the sheet.

- `host.auth.openSignIn` is refused while `acquire` runs. It rejects with `auth-required` and the new reason `sign-in-during-acquire`, and no sheet opens. It is not a fault. Before, the user could confirm a purchase for one account, sign in to another account during it, and the other account paid.
- If your `acquire` opens a sign-in, throw `auth-required` instead, before you charge anything. The app offers the sign-in, calls your `signIn` and asks the user to confirm again. A plugin that lets the error pass needs no change.
- The mock host refuses the call in the same way and does not ask your `openSignIn` option. The conformance check `account.sign-in` warns when `acquire` makes the call.
- `AuthRequiredReason` has the new value. `HarnessEngineOptions.onHostCall` gets the name of the entry point as an optional third argument.

## 0.2.2 (host API 1.3)

The host API and the commands are unchanged. The guides and the limits say more about how the app calls a plugin:

- **When `search` is called.** The app now calls it 2 seconds after the user stops typing, from 3 letters on, or at once when the user presses Search. It keeps a finished answer in memory for 10 minutes and shows it again without a new call.
- **One copy of a book.** A download descriptor must hold the files of one format only. The `source` guide says how to choose.
- **The same `displayName` every time.** The host knows an account by this name. A name that changes voids what the user confirmed.
- **New limit `pluginPlacePatienceMs` (3 seconds).** When all places for running plugins are busy, the call that has run longest is stopped after this time. It ends with `rate-limited`, reason `slot-needed`, and it is not a fault.

## 0.2.1 (host API 1.3)

### New: the requests of a failed test

The mock host now keeps a request log, in the words of the app's activity log (host API unchanged). It holds one entry for every `host.fetch`, every redirect hop and every refused request, with the method, address, status, content type, sizes and, on failure, the stage and cause. A request that no fixture answers has the cause `no-fixture`, and the entry names the nearest fixture and what differs from it (query, method, a pinned header or the body). Secrets are hidden as in logs and recorded fixtures. There are no durations.

- `golpo-plugin test` lists, under every failed check, the requests the plugin made in it, in order: at most 20, with a note how many earlier ones were left out. `--json` holds all of them in `requests` of the check.
- In your own tests, read them from `MockHost.requestLog`: `requestLog.entries` (typed `MockRequestEntry`) and `requestLog.lines()`, beside `MockHost.log`.

## 0.2.0 (host API 1.3)

Version 0.1.0 targeted host API 1.2. Version 0.2.0 targets host API 1.3.

### New: contact any website

Some services hand out download links on servers that nobody can list in advance. For a plugin like that, `permissions.network` may now hold the entry `"*"`, which allows any public website.

To use it:

1. Set `"apiVersion": "1.3"` in `manifest.json`.
2. Add `"*"` to `permissions.network`. It may stand alone or beside named hosts. Name the hosts you know anyway, because the user sees them listed.
3. Update the SDK in the plugin project to `^0.2.0`. The range `^0.1.0` does not accept 0.2.0.

What the entry does and does not allow:

- It covers every request, every redirect hop, and every file URL in a download descriptor.
- The other rules stay: HTTPS on port 443 only, no user name or password in the URL, at most 5 redirects, and the app checks again that the host resolves to a public address.
- It never covers an IP address in any notation, a single-label name such as `printer`, a local or reserved name such as `nas.local`, or a name under `.test`. Name a development host such as the mock store yourself.
- `permissions.signIn` never accepts it. Sign-in domains are always named.
- In tests the harness still never uses the network: a request to a host nobody listed needs a fixture, like any other request.
- `golpo-plugin validate`, `pack` and the test harness refuse `"*"` in a manifest whose `apiVersion` is below 1.3, with the code `manifest.invalid-permission` and the message that `"*"` needs apiVersion 1.3 or later.
- Before the install the user reads "Can contact any website". An update that adds `"*"` asks the user again.

An app that supports only host API 1.2 or older refuses a plugin that declares `apiVersion` 1.3. At install it says "This plugin needs a newer version of Golpo. Update the app to use it." (`package.api-too-new`). An installed plugin that is updated to such a version is shown as needing a newer version of Golpo. Declare the lowest `apiVersion` that has everything you use, so that more apps can run your plugin: a plugin that does not use `"*"` keeps declaring `1.0`, `1.1` or `1.2` and runs on the same apps as before.

### Changed for every plugin: what follows a redirect to another host

This changes `host.fetch` in the test harness for every plugin, whatever `apiVersion` it declares. The Golpo app that supports host API 1.3 does the same. Older apps keep the old rule.

- On a redirect to another host only `Accept`, `Accept-Language`, `If-Match`, `If-Modified-Since`, `If-None-Match`, `If-Range`, `If-Unmodified-Since`, `Range` and `User-Agent` go along. Before, only `Authorization`, `Proxy-Authorization` and `Cookie` were dropped, so a key in another header such as `X-Api-Key` went along too. A dropped header does not come back when a later redirect returns to the first host.
- A request body is never sent to another host. A redirect that would send it there (307 and 308, and 301 and 302 for methods other than `POST`) is not followed: `host.fetch` returns its 3xx answer.

If your plugin relies on a header or a body after a redirect to another host, send the request to the new host yourself.

### Also in this release

- The types in `types/host.d.ts` target 1.3. `host` has no new member in 1.3. The mock host supports API 1.3 by default; pass `hostApi: '1.2'` to test what a plugin that declares 1.3 meets on an app that supports only 1.2: no host at all (`IncompatibleApiError`).
- The QuickJS engine of the harness was rebuilt. A long built-in call, such as parsing a very large JSON text or sorting a huge array, now counts against the CPU budget and can be stopped by it. A plugin that fills its memory limit gets the memory-limit error instead of an engine crash.
- `policy/limits.json` has two new limits for the plugin index of built-in plugins (`maxBundledNameChars` and `maxBundledDescriptionChars`). They do not apply to a plugin you write.
- For the few authors who call the manifest helpers of the package directly: `DomainAllowlist.parse(patterns, allowAnyHost = false, max)` has a new second parameter (it was `max`); `validateAllowlist(patterns, field, max, apiVersion)` has a new fourth parameter; `DomainPattern` has `isAnyHost`; `ANY_HOST` is exported. `"*"` is refused unless the caller passes `allowAnyHost` or an `apiVersion` of 1.3 or later.
- The documentation, the skill for coding agents and the README describe API 1.3. The new page section is "Contact any website" in the security guide.
- This file is part of the package.

## 0.1.0 (host API 1.2)

The first release: the `golpo-plugin` command, the test harness and mock host, the conformance suite, the types for host API 1.2, the project template, the skill for coding agents and the documentation.
