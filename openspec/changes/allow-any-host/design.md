# Design

## Context

`DomainAllowlist` (`packages/golpo_core/lib/src/plugins/domain_allowlist.dart`) is the one gate for a plugin's URLs. It has three ports: `HostRules.kt` (`app/android/`), `TransferRules.swift` (`app/ios/`) and `allowlist.ts` (`packages/plugin_sdk/src/manifest/`), held together by shared vectors. The patterns travel to the native engines as strings. Address vetting, pinning, the redirect limit and header rules are separate checks and already run on every hop.

## Goals / Non-Goals

Goals: one opt-in entry for any public website, with the same meaning in all four implementations; no weaker rule for anybody else. Non-goals: see the proposal.

## Decisions

### D1. `"*"` is a third kind of entry, not a wildcard

`DomainPattern` gains an any-host form whose text is `*`. It matches a normalised host that looks public (D2). `*.com`, `*.co.uk`, `**`, `*.*`, `*x` stay refused by the grammar. Alternative: treat it as a wildcard over the root. Rejected, because the wildcard means exactly one label.

### D2. The matcher checks the name's shape

A named entry can never be `localhost`, `printer` or `router.lan`, because the entry itself is refused when the manifest is read. So being on the list was the only thing that kept such hosts out. The any-host form therefore matches only a name that:

- `normalizeHostName` accepts, which refuses an IP literal in every spelling;
- has at least two labels;
- does not end in a special-use or local-only label (`specialUseNames`), nor in `test`. A named entry may end in `test` (the mock store does); `"*"` does not cover it, so the development store is reachable only by a plugin that names it.

A public suffix that is itself a host (`s3.amazonaws.com`) is covered: real files live there.

### D3. Only a plugin's manifest may use it

`DomainAllowlist.parse` also serves the app's own requests: the update check, package downloads and the repository resolver, some with a host taken from a URL. `parse` therefore keeps refusing `*` unless the caller passes `allowAnyHost: true`, which only the manifest paths do. A URL whose host is `*` stays an error.

### D4. Plugin API 1.3

`hostSupportedApi` and the SDK's `HOST_API` become 1.3. The network rule reports `manifest.invalid-permission` for `permissions.network[i]` when a lower version declares `*`: `"*" (any public website) needs apiVersion 1.3 or later`. No host member is added.

### D5. Development hosts

The exemption for the mock store (add-reference-plugins D9) applied to a listed development name that passed the allowlist. It now also needs an entry that names the host, exact or wildcard (`namesHost`), in the Dart client, the Kotlin hop policy and the Swift audit. With only `"*"`, a development name is treated like any other host: public trust roots, and a private address is refused.

### D6. Files whose address carries a secret

The narrowing of add-librivox-debrid D11 stays. Such a file keeps the entries under its URL's own registrable domain. When the plugin declares `"*"`, the narrowed list also gets the registrable domain itself and a single-label wildcard for each level between it and the URL's host (`*.weur.cdn.example` and `*.cdn.example` for `n1.weur.cdn.example`), so the link itself works on a host nobody listed and a redirect elsewhere is still refused. The list never holds `*`. This is stricter than an ordinary file of the same plugin on purpose: the address itself is the key. Alternative: an any-depth form for the engines. Rejected: a new pattern form in three matchers for a case nobody has seen.

### D7. Samples

A sample URL goes to the platform audio player, which resolves names and follows redirects itself. The list was the only thing between a plugin and a private address there. For a plugin with `"*"` the host now downloads the sample through `SecureHttpClient` (every rule above, `SampleLimits`: 20 MiB, 60 seconds) into a temporary file, and the player gets the file. The file is deleted when the sample stops. Plugins with a named list stream as before.

### D8. Wording

One set of texts in `plugin_detail_text.dart`, used by the consent sheet, the update sheet, the detail screen and the search sources sheet, in both editions:

- line: "Can contact any website";
- explanation: "This plugin isn't limited to a list of websites. It can send what you type into it to any site.", or with secret settings or secure storage "... It can send what you type into it, including keys you enter, to any site.";
- with secret settings, the storage line under "Keys you can enter" no longer says "to the hosts listed above", which would be untrue.

The consent sheet draws the line as the existing bordered warning. In the update sheet it is a warning under "New access".

### D9. What the permission difference counts

`"*"` is an addition unless the old version had it. Named hosts added beside an existing `"*"` are no addition when it already covers them. Dropping `"*"` is a removal and needs no consent; a named host that stays, or that `"*"` covered, is then no addition.

### D10. What follows a redirect to another host (NET-102)

`host.fetch` dropped only `Authorization`, `Proxy-Authorization` and `Cookie`. A key in any other header, such as `X-Api-Key`, went along, and with `"*"` the target can be any site. The rule is now a list of what is safe, for every plugin and every API version: `Accept`, `Accept-Language`, `User-Agent`, `Range` and the conditional headers. Nobody can list all header names that carry a key. A dropped header does not return on a later hop.

A request body never goes to another host. No rule names a reason to send it there. A redirect that would repeat a body (307 and 308, and 301 and 302 for methods other than `POST`) is checked and then not followed; the plugin gets the 3xx answer. Alternative: a new error reason. Rejected, because returning a 3xx that was not followed is what the API already promises. Alternative: follow without the body. Rejected, because the server would get a request that the plugin never made.

The Dart client and the SDK's mock host and live transport share the rule and the vectors. The Kotlin and Swift engines send no descriptor header beyond the first origin, which is stricter.

### D11. A built-in plugin that asks for new access (NET-102)

The launch run applies a newer built-in version only when it asks for nothing new; its consent hook declines. No screen offered the declined version, so the first built-in plugin with new access (LibriVox with `"*"`) could never have updated. The host now lists the newer built-in versions that are left (`PluginHost.bundledUpdates`) and applies one with a given consent hook (`updateBundled`). The plugin list shows "Update available", and the plugin's "Updates" card shows the Update button, in every edition. The button opens the existing permission change screen. No sheet opens by itself at launch.

### D12. The user may lift the list of one plugin (NET-103)

Owner decision of 2026-12-30: "Give the option for a plugin to connect to any website as an option in settings. Warn the user before they select this option." It helps with a plugin that lists its hosts but gets links to hosts nobody listed.

- **Where**: a switch "Allow any website" in the access card of the plugin's own page (Settings, Plugins), per plugin, off by default, in every edition. There is no switch for all plugins at once: the decision is about one plugin's author. It is not shown for a plugin that declares `"*"` (it has the access) or no network domain at all (it never gets any).
- **Warning first**: turning it on opens a dialog; nothing changes until "Allow any website" is pressed there. "Cancel" is the safe choice, and dismissing the dialog is a cancel. It names the plugin and says that it can then send anything it knows to any website: what the user types into it, the books it looks up, and (with a secret setting or secure storage) keys, also those entered earlier. It says that Golpo does not check those websites, and that the user should allow it only for a plugin they trust. Turning it off asks nothing.
- **What it does**: the plugin's effective list gets `"*"`, in one place, from which `host.fetch`, downloads, texts, covers, samples and the engines all take it. Every other rule stays as with a declared `"*"`: HTTPS only, no IP literals, no private or local addresses, D5 development hosts, D6 secret links, D7 samples through the host, D10 redirects. Sign-in domains are not widened.
- **Effect at once**: a request that starts after the change follows it; running `host.fetch` requests are aborted. The exception is a download that is under way: it keeps the list it started with, also for its files that have not started, because the engine gets the files behind the first together. The next download follows the change.
- **Stored** by plugin id with the plugin's other host-side state, never where a plugin can read or write it. Not in the backups Golpo makes, and restoring one neither makes nor changes a choice. The operating system's own device backup (Android's, for example) copies the app's database and may carry the choice, together with the plugin it is about. Removed with the plugin. It ends when the plugin's signing key changes and stays over an update by the same key. An unsigned plugin has no key that shows who made an update, so its choice ends at every update. The update sheet says so ("After this update, you need to allow any website again."); an update that needs no approval shows no sheet. When the choice stays, the sheet does not promise that keys go only to the listed websites.
- **The plugin is not told**, so there is no new API member or version, and authors still list their hosts.
- The access card says "Can contact any website (allowed by you)". The request log's explanation of a refused unlisted host names the switch.

Alternative: one switch for all plugins. Rejected: it would also open plugins the user never thought about.

## Risks / Trade-offs

- [A plugin with `"*"` can send anything it knows anywhere] -> said on every consent screen; the network guide tells authors to list hosts when they can; revocation still applies.
- [A plugin that sent a custom header or a body through a redirect to another host stops working] -> no bundled plugin, the mock store or a documentation example did (D10); the plugin gets the 3xx answer and can ask the new host itself. Descriptor headers of downloads never leave the first origin.
- [On iOS the system may follow a redirect while the app is suspended, and the engine judges it afterwards] -> as before; a request to a private host needs a trusted certificate there, and the body is discarded.
- [Four matchers may drift] -> the shared vectors gain any-host cases for all of them.

## Migration Plan

None. No stored data changes. Going back to an app with API 1.2 shows such a plugin as "Needs update".

## Open Questions

None.
