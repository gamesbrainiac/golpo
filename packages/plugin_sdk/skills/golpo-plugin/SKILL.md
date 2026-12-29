---
name: golpo-plugin
description: Use when creating, changing, testing, signing, packaging or debugging a Golpo plugin (a project with a manifest.json for the Golpo audiobook app, built with the golpo-plugin command of @golpoaudio/plugin-sdk). Covers scaffolding, the manifest and its permissions, entry points, the sandbox, secrets and credit spending, tests with the harness, conformance, signing with a test key and installing in the app.
---

# Writing a Golpo plugin

A Golpo plugin is one JavaScript bundle plus a `manifest.json`, run in a sandbox inside the Golpo app. It reaches the world only through the `host` object. Follow the steps in order. Do the work with the `golpo-plugin` command and the files it writes; do not invent manifest fields, host members or flags.

## Where the full docs are

This skill is a short path through the plugin author docs. Paths like `guides/security.md` below are relative to the docs folder:

- In a plugin project, or anywhere the SDK is installed: run `golpo-plugin docs --sources` (offline) to print the folder.
- In the Golpo repository: `docs/plugins/`.

Read the named page before you act on a rule you are unsure of. The reference pages (`reference/manifest.md`, `reference/host-api.md`, `reference/entry-points.md`, `reference/limits.md`, `reference/errors.md`) are generated from the SDK and are exact; this file is not.

## 1. When to use this skill

Use it for any task on a Golpo plugin: a new one, a change to `manifest.json` or `src/`, a failing check, a package to sign or install. Do not use it for the Golpo app itself.

## 2. Scaffold

`golpo-plugin init` writes a working search plugin (manifest, `src/index.ts`, grants file, fixtures, `conformance.json`, `package.json`, `tsconfig.json`, README, `.gitignore`) and this skill. It refuses a folder that is not empty and never overwrites.

```sh run
golpo-plugin init my-plugin --id org.example.myplugin --name "My Plugin"
cd my-plugin
```

Then, in the project, `npm install` puts `@golpoaudio/plugin-sdk` in `node_modules` (needed for editor types; every command below also works from the SDK's `bin`). `npm run validate`, `build`, `test`, `pack` and `sign` are scripts for the commands below. Start from this project and change it; do not write a manifest from nothing. Guide: `guides/getting-started.md`.

## 3. The manifest

`manifest.json` is checked by `golpo-plugin validate` with the app's own rules and error codes. Reference: `reference/manifest.md`.

- **id**: reverse DNS, lowercase letters, digits and single hyphens in dot-separated segments, at least two segments, 3 to 100 characters. A last segment of `setting` is refused (it would collide with secret-setting keychain names). Never change an id between versions.
- **version**: semantic version. Every changed package needs a higher one.
- **apiVersion**: the host API as `major.minor`. The SDK targets 1.4. Use `1.0` unless you need a later feature: the `secret` setting type (1.1), the `preparing` detail of `getDownload` (1.2), the network entry `"*"` (1.3) or `tags` on an item (1.4). The host runs a plugin with the same major and a minor not above its own.
- **capabilities**: only those you implement: `search`, `source`, `account`, `metadata`, `progress-sync`, `texts`. Each requires entry points (section 4).
- **permissions.network**: the hosts `host.fetch` may reach, and nothing else. Bare host names only: no scheme, port, path, IP address, `localhost` or public suffix. An exact entry does not cover subdomains. `*.cdn.example.org` covers exactly one label below it, not `cdn.example.org` and not deeper. List both when you need both. Requests, redirects and every file URL in a download descriptor must be HTTPS on port 443 and match the list. An empty list means no network. The entry `"*"` (`apiVersion` 1.3) allows any public website. Use it only when the service hands out links on hosts you cannot list in advance: the user then reads "Can contact any website" before installing. HTTPS, port 443, the ban on IP addresses, local and `.test` names, and the private-address checks still apply, and `permissions.signIn` never accepts it. On a redirect to another host `host.fetch` sends only `Accept`, `Accept-Language`, `User-Agent`, `Range` and the conditional headers, and never a request body: a redirect that would send one is returned as its 3xx answer. In tests an unlisted host then needs a fixture like any other; the harness never uses the network.
- **permissions.secureStorage**: `true` only when the plugin keeps tokens or keys. Required with `account`.
- **permissions.signIn**: exact hosts where the user types a password. Required (non-empty, each matched by a network entry) with `account`; forbidden without it.
- **settings**: choices the user makes: types `string`, `boolean`, `enum`, `integer`, `secret`. A `secret` is a key the user types (such as an API key): it needs `apiVersion` 1.1, default `""`, and is stored in the device keychain, shown in the app only as "Set" or "Not set", excluded from backups and logs, and deleted with the plugin. Read it with `host.settings.secret(key)` (null when unset); `host.settings.get` returns null for it. Never use a `string` setting for a token or password: the host does not treat it as secret. Passwords use sign-in.
- **bundle**: `golpo-plugin build` writes the file and its SHA-256.

Also keep `src/golpo-grants.d.ts` equal to the manifest: the types of `host` depend on it, and `definePlugin` checks the declaration.

## 4. Entry points

Export them with `definePlugin` in `src/index.ts`, as the template does. Each failure is `throw host.PluginError(code, message, options)` with one of `auth-required`, `not-entitled`, `rate-limited` (give `retryAfterSeconds`) or `network`. Never throw a plain `Error` or `plugin-fault` yourself: the host counts it as a fault. `host.fetch` resolves for every HTTP status: check `response.status`. Reference: `reference/entry-points.md`, `reference/host-api.md`.

| Capability | Entry points | Notes |
| --- | --- | --- |
| `search` | `search(query, page)`, `getDetails(id)` | At most 100 items per page. `nextPage` is null or absent on the last page. Ids are stable; `getDetails` returns the id it was asked for. Optional `tags` on an item (`apiVersion` 1.4) say what the source knows, such as `M4B`: at most 3 of at most 16 characters, never a price, a credit cost or a badge of the app (`Owned`, `Free`, `In library`), never a guess and never an extra request. `not-entitled` reason `not-found` for an unknown id. Guide `guides/search.md`. |
| `source` | `getDownload(id)` | Returns a download descriptor, see section 7. Guide `guides/source.md`. |
| `account` | `signIn`, `signOut`, `getAccount`, `acquire(id, method, options)` | Sign-in through `host.auth.openSignIn` only. Guide `guides/account.md`. |
| `metadata` | `lookupMetadata(query)` | At most 10 candidates. Guide `guides/metadata.md`. |
| `progress-sync` | `pushProgress(entries)`, `pullProgress(since)` | Guide `guides/progress-sync.md`. |
| `texts` | `searchTexts`, `getTextDownload(id, format)` | One file, no content key. Guide `guides/texts.md`. |

Combined store-style plugin: `guides/combined.md`.

## 5. The sandbox

The plugin runs in QuickJS with a fixed set of globals. There is no file system, no `fetch`, `XMLHttpRequest` or sockets, no timers (`setTimeout`), no `require` or dynamic `import()`, no `process`, `Buffer`, `console`, `URL`, `TextEncoder`, `atob`, `crypto`, `performance`. `golpo-plugin build` refuses `eval`, `new Function` and banned imports; the engine itself does not block `eval`, so never use it. Use `host.fetch`, `host.log`, `host.storage`, `host.secureStorage`, `host.settings`, `host.crypto.randomBytes` and `host.crypto.sha256`; never `Math.random` for a secret. Main limits: 2 seconds CPU per call, 30 seconds per call (120 for `acquire`, `getDownload`, `signIn`), 64 MiB heap, 2 MiB per value crossing the boundary, 20 seconds per fetch, 1 MiB plugin storage. Five faults in ten minutes suspend the plugin. Exact numbers: `reference/limits.md`. Full table of what is refused and what to use: `guides/security.md`, section "What the sandbox forbids".

## 6. Secrets and spending: hard rules

- Never log, return or put in an error message a token, cookie, password, API key or any URL carrying one. The host redacts what it knows, but only as a safety net. Log the method, the path without its query, the status and counts.
- Keep tokens in `host.secureStorage` (needs `secureStorage: true`), not in `host.storage`, settings or module variables. `signOut` must remove every key that grants access.
- Never put a token in a URL query unless the service leaves no other way.
- Never ask the user for a password in your own words. Use `host.auth.openSignIn` with `host.auth.callbackUrl` as given, an OAuth `state` and PKCE from `host.crypto`.
- Never open a sign-in from `acquire`: the host refuses it (`auth-required` reason `sign-in-during-acquire`). When the session cannot be refreshed, throw `auth-required` before charging; the app offers the sign-in and the user confirms again.
- Spending credits happens only inside `acquire`, which the host calls after the user confirms the exact cost. Use `options.confirmationToken` as the store's idempotency key; charge exactly the confirmed cost once. Never buy, renew or top up from any other entry point. There is no money purchase or price in the API. Report a live whole-number `creditBalance` in `getAccount`.
- Do not forward user data to hosts that have no part in the feature. No analytics.

## 7. Download descriptors and integrity

`getDownload` and `getTextDownload` return a descriptor; the plugin never writes files. Each file needs `url` (HTTPS, on the allowlist, unique), `sizeBytes` (integer, from the source; never invented) and `mimeType`. Set `sha256` (64 lowercase hex digits, the digest of the bytes as served) only when the source gives one; never compute or invent a digest for a file you did not read. `headers` are limited and host-owned names are refused. Optional `contentKey`, `chapters` and `expiresAt` follow `reference/entry-points.md`. One bad file rejects the whole descriptor (`invalid-descriptor`).

## 8. Tests: harness and fixtures

The harness runs the bundle in the app's own engine with the app's limits and host rules. Tests never use the live network and never hold real credentials.

- `fixtures/*.json` (format 1) hold recorded answers to `host.fetch`. Every request the plugin makes needs one, or the call fails with `no-fixture`. Write them by hand or scrub them: no real tokens, cookies, passwords or account data; use obviously fake values.
- `conformance.json` names the sample queries and ids the suite uses.
- When a plugin does not work, read the request log first. In `golpo-plugin test` a failed check lists the requests the plugin made in it, each with its stage and cause (`[refused: host-not-in-manifest]`, `[refused: no-fixture]`). In your own tests read `host.requestLog.entries` or `host.requestLog.lines()`. In the app, open Settings, Plugins, the plugin, "Activity log", then "Failed requests". Guide `guides/troubleshooting.md`, section "Read the request log". Never paste a log with a secret in it: see `guides/security.md`, "What the request log holds".
- Write your own tests with `bundlePlugin` and `MockHost` from `@golpoaudio/plugin-sdk` (examples: `docs/plugins/examples/*/test` in the Golpo repository, https://github.com/gamesbrainiac/golpo). Test the cases conformance cannot reach: errors, paging end, secrets absent from logs.
- Example plugins to copy from: `org.golpo.librivox` (search and source), `org.golpo.gutenberg` (texts), `org.golpo.openlibrary` (metadata), `org.golpo.mockstore` (account, credits, protected downloads; DEVELOPMENT ONLY, it talks to a test store). In the repository they are under `plugins/`.

## 9. Check, conformance, package, sign

Run these in the project. Fix the first failure before going on.

```sh run
golpo-plugin validate
golpo-plugin build
golpo-plugin test --conformance
```

`test --conformance` needs no network and exits 0 only when every check passes (1 a check failed, 2 the suite could not run). `--json` prints JSON. `--live <file>` is DEVELOPMENT ONLY: it runs against a local test server (the repository's mock store) instead of fixtures; do not point it at a real store.

While you develop, sign with a TEST ONLY key you make yourself. It is for your own devices: the author signs what they publish with their own publisher key, kept private and backed up, because the app pins the key of the first version. Never publish a package signed with a test key. The first-party key belongs to Golpo: never ask for it or search for it. Never sign with a key from the Golpo repository: those are TEST ONLY keys whose private half is public, so anyone can sign with them. Keep `*.key` out of version control (the template's `.gitignore` already does). In CI pass key contents in `GOLPO_PLUGIN_KEY`, never as an option.

```sh run
golpo-plugin keygen --out test-only.key
golpo-plugin pack --sign --key test-only.key
golpo-plugin verify *.golpo
```

`verify` exits 0 when the app would accept the package and it is signed. A signed package from your own key is still **unverified**: only a key in the app's own first-party list gives the first-party level, and a plugin you publish never gets it. Unverified means the user sees a warning at install ("I understand the risk" must be ticked) and at every sign-in, and the plugin has the same sandbox and limits as any other. No manifest field or setting hides the warning. Signing still matters: the app pins the key of the first version, and later updates must use the same key. After any change: build, then sign and pack again. Guide: `guides/publishing.md`.

## 10. Install in the app

This step needs a device or emulator and the app, so it is not run by a test. Golpo has two editions, the store edition and Golpo Open, and both install your plugin in the same way: in the app, open Settings, then Plugins, then Add plugin, then use "Choose a package file" or "Install from link" (HTTPS address of a `.golpo` package or a `manifest.json`, or a repository whose latest release has a package). QR code install does not work yet: the app has no scanner. The app checks the hash, signature and manifest again and shows the consent screen with every permission. There is no public release of the app yet: in the Golpo repository, `make install-android-open` builds and installs Golpo Open on Android, and `make install-android-store` the store edition. A plugin with `account` must have both callback addresses registered with its store, one per edition (`guides/account.md`). `make build-android-dev` is DEVELOPMENT ONLY: a build that also reaches the repository's mock store, for the mock store plugin only. Never give it to a listener.

## 11. Common failures

The code in the message names the cause. Full list with fixes: `guides/troubleshooting.md` and `reference/errors.md`.

| Code or symptom | Usual cause |
| --- | --- |
| `manifest.invalid-field` on `id` | Not reverse DNS, or the last segment is `setting`. |
| `manifest.invalid-permission` | A network entry with a scheme, port, path, IP, public suffix or a bad wildcard, or `"*"` with an `apiVersion` below 1.3. |
| `manifest.inconsistent-permissions` | `account` without `secureStorage: true` or a `signIn` host, or `signIn` without `account`. |
| `manifest.invalid-setting` | Bad `enum` default or options, or a `secret` that needs `apiVersion` 1.1 or a default other than `""`. |
| `package.hash-mismatch`, `package.hash-missing` | The bundle changed after `build`: run `build` again, then sign and pack. |
| `package.bad-signature` | A file changed after signing: sign again. |
| `package.api-too-new` | `apiVersion` above what the app supports. |
| Conformance fails with `no-fixture` | The plugin made a request that no fixture answers. |
| `plugin-fault` reason `exception` | The plugin threw something that is not `host.PluginError`. |
| `network` reason `domain-not-allowed` | A request or redirect target is not on `permissions.network`, or is not HTTPS on 443. |
| `network` reason `address-not-allowed` | The name resolves to a non-public address. |
| `plugin-fault` reason `invalid-descriptor` | A descriptor file without `sizeBytes`, an off-list URL, or a bad `sha256`. |
| Plugin shown as unverified | Expected for every third-party plugin. |
| Plugin suspended | Five faults in ten minutes; fix the cause, the user turns it back on. |
