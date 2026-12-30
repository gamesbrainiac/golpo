---
title: Security, privacy and sandbox
targets: "1.4"
---

# Security, privacy and sandbox

This guide tells you how to handle user data, tokens and logs in a [plugin](glossary.md#plugin). It also tells you how to ask for the least permission and what the [sandbox](glossary.md#sandbox) forbids.

The host, not your code, enforces most of these rules. You still decide what your plugin keeps, logs and sends. Read this guide before you write an `account` plugin.

For the exact limits and permission rules, see [limits.md](../reference/limits.md). For the host functions, see [host-api.md](../reference/host-api.md).

## What you are trusted with

An installed plugin runs inside the sandbox. It can reach only what the host gives it through the `host` object. Three things need care:

- The tokens and cookies of the user's account at the store.
- The user's searches, library and listening progress, which your plugin may send to its service.
- The user's [credits](glossary.md#credit), which `acquire` may spend after the host shows its confirmation.

Golpo has two [trust levels](glossary.md#trust-level), `first-party` and `unverified`. A plugin you publish is `unverified`. The sandbox and the permission rules are the same for both levels. The user sees a warning at install and at every sign-in for an `unverified` plugin. No setting or [manifest](glossary.md#manifest) field hides it. See the limits reference, section "Trust levels", for what the user reads.

## Ask for the least permission

The manifest is a promise to the user. The host shows every request before install and refuses everything else. Ask only for what the plugin needs.

- **[Capabilities](glossary.md#capability).** Declare only the capabilities you implement. Each one adds a line the user reads, such as "Sign in to your account and use credits with your confirmation".
- **Network.** List each host the plugin calls, and no more. An exact entry such as `api.example.org` does not cover its subdomains. Use a wildcard such as `*.cdn.example.org` only when you cannot name the hosts. A wildcard covers exactly one label.
- **Download and sample hosts.** The host checks the URL of every file in a download [descriptor](glossary.md#descriptor) against the same list. If a CDN serves your files, list the CDN.
- **Any website.** The entry `"*"` allows every public website. Use it only when you cannot know the hosts in advance. See "Contact any website".
- **Secure storage.** Set `permissions.secureStorage` to `true` only when you keep tokens or keys. An `account` plugin must set it.
- **Sign-in domains.** List only the exact hosts where the user types a password. The user sees each one, and `host.auth.openSignIn` refuses any other host.
- **Settings.** Declare a setting for a choice the user makes. Do not use an ordinary setting for a token: the host does not treat a `string` setting value as a secret. A key the user types, such as a provider API key, uses a `secret` setting (API 1.1 or later). The host keeps it in the platform keychain. The plugin reads it with `host.settings.secret(key)`. See "Ask for a key with a secret setting".

This manifest excerpt is the smallest that a search plugin needs. It has no secure storage and no sign-in:

```json
{
  "capabilities": ["search"],
  "permissions": {
    "network": ["api.example.org"],
    "secureStorage": false
  }
}
```

An account plugin adds three things: the `account` capability, `permissions.secureStorage` set to `true` and `permissions.signIn` with the login host. Every sign-in host must also match an entry of `permissions.network`.

When a later version adds a permission, the user is asked to consent again. The publishing guide, `guides/publishing.md`, explains the update rules.

## Contact any website

Some services hand out links on servers that you cannot list in advance. A download service may give each file a new CDN host. For such a plugin, declare `"*"` in `permissions.network`. It needs `apiVersion` `1.3` or later:

```json
{
  "apiVersion": "1.3",
  "permissions": {
    "network": ["api.example.org", "*"],
    "secureStorage": false
  }
}
```

`"*"` may stand alone or beside named hosts. Still name the hosts you know, because the user sees them listed.

**Do not use it when you know the hosts.** The user reads a stronger warning before the install: "Can contact any website". Below it stands "This plugin isn't limited to a list of websites. It can send what you type into it to any site." When the plugin has a `secret` setting or secure storage, the warning also names the keys the user enters. An update that adds `"*"` asks the user again.

**Older apps.** An app that supports only API 1.2 refuses the plugin with `package.api-too-new`. The user sees "This plugin needs a newer version of Golpo. Update the app to use it." A manifest that declares `"*"` with an earlier `apiVersion` is refused with `manifest.invalid-permission`. The message says that `"*"` needs apiVersion 1.3 or later. The types and checks for 1.3 need SDK version 0.2.0 or later. Version 0.1.0 does not have them.

**The other rules stay.** They hold for every request, redirect, file, cover and sample:

- HTTPS on port 443 only, with no user name or password in the URL.
- No IP address in any notation, no single-label name such as `printer`, and no local or reserved name such as `nas.local`.
- No name under `.test`. Name such a host yourself when you develop against a mock store.
- No host that resolves to a loopback, private, link-local, shared, multicast or unspecified address. The app checks this again for every redirect.
- At most 5 redirects. On a redirect to another host, `host.fetch` sends only a short list of your headers and never your request body.
- `permissions.signIn` never accepts `"*"`. It always names exact hosts.

**What a redirect carries.** On a redirect to another host, `Accept`, `Accept-Language`, `User-Agent` and `Range` go along. So do the conditional headers `If-Range`, `If-Match`, `If-None-Match`, `If-Modified-Since` and `If-Unmodified-Since`. The host drops every other header, such as `Authorization`, `Cookie` or `X-Api-Key`. A dropped header does not come back when a later redirect returns to the first host. The host does not follow a redirect that would send your request body to another host. You then get the 3xx answer itself, with its `location` header. This happens for 307 and 308, and for 301 and 302 when the method is not `POST`.

**Take care with keys in an address.** A key in the query of a `host.fetch` address goes to the host that you name. Never copy it into an address that a server gives you. The headers of a download file never leave the file's first host. A file link that carries a key from the user's secrets may redirect only inside the link's own domain, also with `"*"`.

### When the user allows any website

A user can turn on "Allow any website" for one plugin on its page in the app. Golpo shows a warning first. The app offers the switch only for a plugin that lists at least one website and does not declare `"*"`.

- **Still list your hosts.** The switch is off for every user at first, and most users never turn it on. A plugin that needs it is broken for them.
- **Your plugin is not told.** No member of the [host API](glossary.md#host-api) says that the switch is on. `host.fetch` answers instead of failing with `domain-not-allowed`. Do not ask the user to turn the switch on in place of a manifest entry.
- **The same rules hold as with `"*"`.** The rules above stay, and so does the rule for a file link that carries a key. The switch never adds a sign-in domain.
- **It can end at any time.** Turning it off applies to the next request and stops a running `host.fetch`. A download that is under way may still finish all its files with the old list. It also ends when the user removes the plugin or when the signing key changes. For an unsigned plugin it ends at every update.

## Handle tokens and user data

### Keep secrets in secure storage

`host.secureStorage` keeps strings in the platform keychain. It exists only with `permissions.secureStorage: true`. The keychain item is private to your plugin, and it does not sync to other devices. Keys use the characters `A-Z a-z 0-9 _ -` and have at most 64 characters. A value has at most 8 KiB. You may keep 32 entries.

Use secure storage for access tokens, refresh tokens, API keys and anything else that grants access. Use `host.storage` for data that is not secret, such as an expiry time. `host.storage` is private to your plugin, but it is not a keychain. Do not put a token in `host.storage`, in a setting, in a module variable that you log, or in a result you return.

This sample stores a session. The tokens go to secure storage. The expiry time goes to `host.storage`. The log entry holds no token:

```ts run entry=saveSession secureStorage=true
export interface Tokens {
  accessToken: string;
  refreshToken: string;
  expiresInSeconds: number;
}

export async function saveSession(tokens: Tokens): Promise<{ stored: boolean }> {
  await host.secureStorage.set('accessToken', tokens.accessToken);
  await host.secureStorage.set('refreshToken', tokens.refreshToken);
  const { expiresInSeconds } = tokens;
  await host.storage.set('expiresAt', Date.now() + expiresInSeconds * 1000);
  // Log the lifetime only. The host would redact a token here, but do not rely on that.
  host.log.info('session stored', { expiresInSeconds });
  return { stored: (await host.secureStorage.get('accessToken')) !== null };
}
```

```json input
[{ "accessToken": "at-8f3k2j5h1g9d", "refreshToken": "rt-p0o9i8u7y6t5", "expiresInSeconds": 3600 }]
```

```json output
{ "stored": true }
```

Rotate tokens in the order that survives a crash. Store the new refresh token before you use the new access token. A store that rotates refresh tokens refuses the old one.

Never put a token in a URL query, a header value you log or an error message. A URL is copied into logs and error reports.

### Ask for a key with a secret setting

Some plugins need a key that the user types, and not a sign-in. A service may hand out a personal API key that the user pastes once. Use a `secret` setting for that key. Do not use sign-in, `host.secureStorage` or an ordinary setting.

- **Use a `secret` setting** when the user already holds the key and the service has no sign-in page. The plugin needs no `account` capability and no `permissions.secureStorage`.
- **Use sign-in** when the user has a password or an OAuth account. Never ask a setting for a password.
- **Use secure storage** for tokens that your plugin gets from the service at run time.

A `secret` setting needs `apiVersion` `1.1` or later. Its `default` must be `""`, and a value has at most 1024 characters. The user sees the key under "Keys you can enter" on the install and update screens. In the settings screen the row says only "Set" or "Not set". The field is masked and never filled in again.

```json
{
  "apiVersion": "1.1",
  "settings": [
    { "key": "providerApiKey", "label": "Provider API key", "type": "secret", "default": "" }
  ]
}
```

The sample below runs against the full manifest in `examples/secret-key/manifest.json`.

The plugin reads the key with `host.settings.secret(key)`. It resolves to `null` when the user has not set the key. `host.settings.get` gives `null` for a secret key, and `host.settings.all` leaves it out.

```ts run entry=readKey manifest=../examples/secret-key/manifest.json
export async function readKey(): Promise<{ hasKey: boolean }> {
  const key = await host.settings.secret('providerApiKey');
  if (key === null) {
    throw host.PluginError('auth-required', 'No provider API key is set');
  }
  host.log.info('key found');
  return { hasKey: key.length > 0 };
}
```

```json input
[]
```

```json error
{ "code": "auth-required" }
```

The check above calls the plugin with no key set. The plugin tells the user to set one, and the log has no key in it.

What the host does with a secret setting:

- It keeps the value in the device keychain. The value is never in the plugin's settings table, a library backup, the database or the exported plugin log.
- It registers the value for log redaction when it hands the value over, and again when the plugin starts.
- It deletes the value when the user removes the plugin. An update that drops the setting, or changes its type, deletes it too.
- The host redacts the key as typed. It also hides the percent-encoded, base64 and hex forms. A value shorter than 6 characters is not matched, so do not log a short key.

Send the key only to the host that needs it. The allowed hosts in `permissions.network` stay the real boundary, because the plugin can change the value before it sends it.

#### A key in a file address

A service may put the key into the address of a file, as a `token` in the query. The host checks each `url` of a [descriptor](glossary.md#descriptor) for a registered secret. It looks at the address as written, with one round of percent-decoding, and in the forms in the list above. When the address holds the key, the host narrows the allowed hosts of that file to the entries under the address's own registrable domain. A redirect to any other host is refused before any request, and the download fails with `unsafe-link`.

State the limits plainly. The host does not recognise a key that has been percent-encoded twice, hashed or split into parts. In that case the file keeps the full list of allowed hosts. Put the key in the address only when the service leaves you no other way. Never add a host to `permissions.network` just to follow a redirect of a file that carries a key.

### Sign out and clear what you hold

`signOut` must remove every key that grants access. A user who signs out expects the plugin to hold nothing that works. When the user removes the plugin, the host calls `signOut` first and then wipes all of your data, secure storage included.

```ts typecheck secureStorage=true
export async function forgetSession(): Promise<void> {
  await host.secureStorage.remove('accessToken');
  await host.secureStorage.remove('refreshToken');
  await host.storage.remove('expiresAt');
}
```

### Sign in through the host

Never ask the user for a password in your own words, and never ask a settings field for one. A `secret` setting is for a key the user types, not for a password they sign in with. The `account` capability gives you `host.auth.openSignIn`, which opens a sheet that the host owns. See `guides/account.md` for the full flow. Five rules belong here:

- Send `host.auth.callbackUrl` to the store as the redirect address, as given. Do not build it yourself. It differs between the store edition and the open edition of the app.
- Always send an OAuth `state` and a PKCE challenge. Check `state` before you use the code. On Android another app can register the same custom scheme.
- Open the sheet from `signIn`, never from `acquire`. The host refuses it there, so that no other account can pay for a confirmed purchase.
- Ask `captureCookies` only for the cookie names you need. The host returns those cookies from your sign-in hosts and puts them in your cookie jar.
- You never see the page, what the user typed or any other cookie.

Make the `state` and the PKCE verifier from `host.crypto.randomBytes`, and the PKCE challenge from `host.crypto.sha256`. Both come from the host and need no permission. Never use `Math.random` for a secret. The engine seeds it from the clock, so a value made from it is guessable. The [host API](glossary.md#host-api) lists both functions and their limits in [its reference](../reference/host-api.md).

### Send only what the service needs

Your plugin sees the user's searches, the ids of their titles and, with `progress-sync`, their listening positions. Keep to what each capability needs.

- Send a request only to the service that the plugin is for. Do not forward user data to a host that has no part in the feature.
- Do not add identifiers, analytics or tracking calls. Every host you call is shown to the user, who reads each one as a place their data may go.
- Keep no more than you need. Your plugin storage has a 1 MiB quota, and the user can remove the plugin at any time.
- Say in your publishing text which service the plugin talks to and what it sends.

## Keep secrets out of logs and errors

`host.log` writes to your plugin's own log, which the user can read and export. The host redacts secrets from that log. It is a safety net, not a licence to log tokens.

### What the host hides

The host replaces a secret with `[redacted]` before the entry is stored, again when it is written and whenever the log is read or exported. It hides secrets in two ways:

- **By value.** The host remembers each value that your plugin reads or writes in secure storage. It also remembers each cookie in your jar, each `Authorization` credential and `Cookie` value that your plugin sends. It also remembers the callback URL of a sign-in, with its query and fragment values. It also remembers each captured cookie, the header values of a download descriptor and each [content key](glossary.md#content-key). It hides these where they occur in the message or the fields. It also hides their percent-encoded, JSON-escaped, base64 and base64url forms.
- **By pattern.** The host hides `Authorization`, `Cookie` and `Set-Cookie` values, `name=value` pairs and fields whose name is sensitive. It also hides the user info of a URL, and `Bearer` tokens and JWTs in text. Sensitive names include `token`, `access_token`, `refresh_token`, `secret`, `password`, `api_key`, `session`, `signature` and `contentKey`, in any case.

The same redaction applies to the message of an error that your plugin throws, so a token in an error message is hidden too. The host cuts that message to 200 characters.

### What the host cannot hide

The host cannot hide a secret that it has never seen and that no pattern matches. State the limits plainly:

- A token that arrives in a response body and that you have not yet stored is not known by value. A field named `access_token` or `refresh_token` is caught by name. A token under a name like `sid2` is not.
- A secret that you change before you log it, such as a hash, a reversed or re-encoded value, is not caught.
- A secret that you split over two log entries is not caught.
- A value shorter than 6 characters is not matched by value.
- The host remembers at most 128 secrets per plugin. A newer secret pushes out the oldest.
- A value that you keep in `host.storage` or in an ordinary setting is not registered, so only the pattern rules protect it. A `secret` setting is registered, as the next section says.

So the rule stays simple: do not log a secret. Log what happened and how it ended, not what you sent or received.

```ts run entry=describeRequest
/** The part of a URL that is safe to log: no query and no fragment, which often carry tokens. */
export function describeRequest(method: string, url: string): string {
  const cut = url.search(/[?#]/);
  return `${method} ${cut < 0 ? url : url.slice(0, cut)}`;
}
```

```json input
["GET", "https://api.example.org/books?q=dracula&api_key=sk-12345678#top"]
```

```json output
"GET https://api.example.org/books"
```

Follow these habits:

- Log the method, the path without its query, the status and the count of results.
- Log a flag such as `hasRefreshToken: true`, not the token. Do not log the first or last characters of a token.
- Never log a request or response object, a header map or a cookie list whole. Pick the fields you need.
- Never put a secret in the message of a `host.PluginError`. The message is for people. The `code` carries the meaning.

This sample refreshes a session. It reads the token only to send it, logs the status and throws errors that name no secret:

```ts typecheck network=login.example.org secureStorage=true
interface TokenReply {
  access_token: string;
  refresh_token: string;
  expires_in: number;
}

export async function refreshSession(): Promise<void> {
  const refreshToken = await host.secureStorage.get('refreshToken');
  if (refreshToken === null) {
    throw host.PluginError('auth-required', 'Signed out');
  }
  const response = await host.fetch('https://login.example.org/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=refresh_token&refresh_token=${encodeURIComponent(refreshToken)}`,
    responseType: 'json',
  });
  if (response.status !== 200) {
    host.log.warn('refresh refused', { status: response.status });
    throw host.PluginError('auth-required', 'The store refused the refresh');
  }
  const reply = response.body as unknown as TokenReply;
  await host.secureStorage.set('refreshToken', reply.refresh_token);
  await host.secureStorage.set('accessToken', reply.access_token);
  host.log.info('session refreshed', { expiresInSeconds: reply.expires_in });
}
```

Write a fixture by hand, or record one with the `record` option of `MockHost` in a script of your own. The `golpo-plugin test` command has no record flag. Record mode redacts tokens, cookies and secret-named fields from the files it writes, and it refuses to run when the `CI` variable is set. Check every fixture before you commit it, and replace any secret that is left with `[REDACTED]`.

## What the request log holds

Golpo writes an entry to the plugin's activity log for every network request made for it. The user can read, copy and export these entries. The troubleshooting guide, `guides/troubleshooting.md`, shows how to read them. This section says what is in them.

### What it never holds

- **Keys and tokens.** Every entry passes the same redaction as `host.log`, so a registered secret appears as `[redacted]`. That covers the values of `secret` settings, secure storage, `Authorization` and `Cookie` headers and the callback address of a sign-in. See [What the host hides](#what-the-host-hides).
- **Sign-in contents.** The address of a sign-in shows its origin, its path and the names of its query parameters, never their values. The detailed log keeps no headers or contents of a sign-in exchange, and none of a request that carries a secret in its body.
- **Private parts of download links.** A link to an audiobook, text or sample file may open the file for anybody who holds it. Such an entry shows the host, the file extension and the names of the parameters. It never shows the path or a value.
- **User info.** A user name or password in an address never appears.

### What it can hold

- **Search terms and other values in an address.** For `host.fetch` the entry shows the whole address after redaction, with the query. A search for a title or a name is visible in it.
- **Headers and contents, while the detailed log is on.** The user turns it on per plugin. It then keeps the headers of each request and answer of `host.fetch`, and the first 2000 characters of a text body each way. It does not keep a body of binary content or of a file transfer. It turns itself off after 24 hours. Entries made while it was on stay in the log until newer ones replace them or the user clears the log.

A body can hold names, titles and other personal data. Do not ask a user to turn the detailed log on for a service that sends more than the plugin needs.

### Its limits

The log hides what the host knows or can recognise. A secret that your plugin changed itself, such as a hash, a reversed or re-encoded value or one split over two parameters, cannot be recognised. A token that arrives in an answer under an unusual name, and that the plugin has not stored, may stay readable in the detailed log. A request body larger than 32 KiB is not checked, so the detailed log keeps no body for it.

### Look over an export before you send it

The user saves the log with "Export log". The file has one line for each entry, oldest first. Each line has the time in UTC, the level, who asked, a readable message and all fields as JSON. Ask the user to send it only to you. Before you pass it on, or before you attach it to a public report:

1. Search the file for `authorization`, `cookie`, `token`, `key`, `secret`, `password` and `session`. Each value should read `[redacted]`.
2. Search for `requestBody` and `responseBody`. A line that has them came from the detailed log. Read each one for names, e-mail addresses and anything the user searched for.
3. Read the addresses that carry a query. They show the search terms.
4. Remove or replace what you find. Send a short excerpt of the failing requests rather than the whole file.

## Spend credits only with the host's confirmation

The host owns the confirmation of every credit spend. It shows a sheet that names the title, your plugin and the exact number of credits. No setting of the app or of your plugin skips it. The host calls `acquire` only after the user taps.

- `acquire` gets a `confirmationToken`. It is single-use, it is good for one title of your plugin and it expires after 60 seconds.
- Use the token as the store's idempotency key. Then your own retry after a network error can never charge twice.
- Charge exactly the cost the user confirmed, once. Do not charge a call that has no token.
- There is no money purchase in the plugin API. Availability is only free, owned or a credit cost.

```ts typecheck network=api.example.org
export async function chargeOnce(id: string, confirmationToken: string): Promise<{ status: 'owned' | 'pending' }> {
  const response = await host.fetch(`https://api.example.org/titles/${encodeURIComponent(id)}/acquire`, {
    method: 'POST',
    headers: { 'Idempotency-Key': confirmationToken },
    responseType: 'json',
  });
  if (response.status === 402) {
    throw host.PluginError('not-entitled', 'Not enough credits');
  }
  return { status: response.status === 202 ? 'pending' : 'owned' };
}
```

### The residual risk

The host cannot fully stop a plugin from spending credits without the user. A plugin may call its store directly with `host.fetch`, from any [entry point](glossary.md#entry-point), on a host that it listed in `permissions.network`. The host cannot see inside that request.

The host reduces the harm. It does not prevent it:

- Around every `acquire` the host reads the balance with `getAccount`. It compares each balance with the credits the user confirmed.
- A drop that no confirmed spend explains, or a drop larger than the confirmed spends, suspends the plugin and raises an alert. The alert says how many credits were used.
- The check works on the balance your plugin reports. A plugin that reports a false balance while it spends is not detected.
- A drop is found only at the next read. The credits are already gone then.
- The host cannot tell a plugin that spent from a store that billed late or a user who spent on the store's website. It suspends in all these cases, and the user turns the plugin back on.

For you as an author, this means three things. Report `creditBalance` in every signed-in `getAccount` answer, from live data, as a whole number of credits. Make no purchase, renewal or top-up outside a confirmed `acquire`. Bill within an hour of the confirmation. A user who installs an `unverified` plugin that has the `account` capability is told to install it only if they trust its author. That is the real protection.

## What the sandbox forbids

Your plugin runs in QuickJS, a small JavaScript engine, with a fixed list of globals. This table lists what the sandbox forbids, why, and what to use instead. One row is a rule of the SDK build and not of the engine: see "What the sandbox does not block".

| Forbidden | Reason | Instead |
| --- | --- | --- |
| The file system: `fs`, `std`, `os` and any path | The engine has no file access compiled in, so a plugin cannot read the user's files or write to the device. | Keep small data in `host.storage` and secrets in `host.secureStorage`. Return a download descriptor and let the host fetch and store the files. |
| Native code: native modules, WebAssembly and any call out of the engine | Only the interpreter runs, inside memory, stack and CPU limits. Native code would run outside them and could not be reviewed. | Write plain JavaScript or TypeScript. Bundle pure JavaScript packages with `golpo-plugin build`. |
| Undeclared network: `fetch`, `XMLHttpRequest`, `WebSocket`, `EventSource` and sockets | The engine has no network. The user consents to each host in `permissions.network`, or to any website for `"*"`, and the host checks every request against that list. | Call `host.fetch` and list the host in `permissions.network`. For live updates, ask again in a later call. |
| Unsafe requests through `host.fetch`: plain `http`, a port other than 443, an IP address, user info in the URL, a redirect to a host that is not listed, and a name that resolves to a non-public address | These requests would bypass the user's consent or reach the user's own network, such as a router or a cloud metadata service. The host checks every redirect and every resolved address. | Use `https` and the name of a host on your list. A request that fails with `domain-not-allowed` or `address-not-allowed` needs a changed manifest or a different host. |
| Dynamic code evaluation: `eval`, `new Function` and a string passed to a timer | Code built at run time cannot be reviewed or signed with the plugin. The SDK build refuses it. The engine does not block it. | Write the code out. Use `JSON.parse` for data and a `switch` or a table of functions to choose behaviour. `golpo-plugin build` refuses `eval` with the error `build.eval`. |
| Timers: `setTimeout`, `setInterval` and `setImmediate` | A call must end within its deadline and CPU budget. A plugin has no work after the call returns, and nothing wakes it. | `await` host calls. `queueMicrotask` exists. To ask the app to try again later, throw `rate-limited` with `retryAfterSeconds`. |
| Loading code at run time: `require`, `import()`, static `import` in the final bundle, Node.js modules and remote code | The sandbox has no module loader. Remote code is never fetched or trusted. | Import normally in your source. `golpo-plugin build` bundles it. It refuses a Node.js built-in or a URL import with `build.banned-import` and a dynamic `import()` with `build.dynamic-import`. |
| Node.js, browser and debugging globals: `process`, `Buffer`, `window`, `navigator`, `console`, `print`, `gc` | The engine ships only the ECMAScript built-ins. A smaller surface is easier to review and is the same in every build. | Write logs with `host.log`. Read time with `Date`. Do not use an npm package that needs these globals. |
| Web helpers: `URL`, `URLSearchParams`, `TextEncoder`, `TextDecoder`, `atob`, `btoa`, `crypto` | The engine has no web platform APIs. | Write a small parser for the query, as in the host API document. Or bundle a pure JavaScript package. For secure random numbers, see "Sign in through the host". |
| Timing and memory side channels: `performance`, `SharedArrayBuffer`, `Atomics`, `WeakRef` and `FinalizationRegistry` | The host removes them. They give a plugin a high-resolution clock, shared memory or a view of garbage collection. | Use `Date` for time. Copy data instead of sharing it. |
| Other plugins' data: their storage, secure storage, cookies and logs | Each plugin has a private store, keyed by its own id. A plugin cannot name another plugin's data. | Keep your own copy in `host.storage` or `host.secureStorage`. |
| Response cookies: `Set-Cookie` in the headers of a response | The host keeps cookies in a jar that is private to your plugin, and it sends them for you. | Let the jar do its work. To get a cookie value after a sign-in, name it in `captureCookies`. |
| Host-owned headers: `Host`, `Content-Length`, `Accept-Encoding`, `Connection`, `Transfer-Encoding`, `Upgrade` and every `proxy-` header | The host sets them for the secure transport. It removes yours without an error. | Leave them out. You may set `User-Agent`, `Authorization`, `Cookie` and your own headers. |
| Reading the sign-in page, the password the user typed, or any cookie you did not name | The password belongs to the store. The host shows the page and returns only the callback address and the named cookies from your sign-in hosts. | Use `host.auth.openSignIn` with OAuth, `state` and PKCE. Ask `captureCookies` for the names you need. |
| Hiding or skipping the sign-in warning of an `unverified` plugin | The user must know that the plugin will see the account they sign in to. No argument, setting or manifest field turns it off. | Nothing. Explain in your publishing text who made the plugin. |
| Spending credits without the host's confirmation | Every spend needs the user's tap. See "The residual risk": the host can detect a hidden spend but cannot block it. | Spend inside `acquire`, with the confirmation token as the idempotency key. |
| Buying with money, or showing a price | The plugin API has no money method and no price. Availability is only free, owned or a credit cost. | Report the credit cost in `availability`. Send the user to the store's own site to buy credits. |
| Work beyond the limits: more than 2 seconds of CPU in a call, a 64 MiB heap, a 2 MiB value across the boundary, a call longer than its deadline | The limits keep the app responsive and the device safe. A plugin that breaks them is stopped, and 5 faults in 10 minutes suspend it. | Return smaller pages, do less work per call and split long work across calls. The limits reference lists every number. |

## Before you publish

Check each item. The command or place that proves it is in the second column.

| Check | How to prove it |
| --- | --- |
| Every host in `permissions.network` is used | Search your source for each host name. Remove any that you do not call. Remove `"*"` when you can name the hosts instead. |
| `permissions.secureStorage` is `true` only for a plugin that stores a token or key | Read `manifest.json`. |
| No secret reaches a log or an error message | Run your tests, then read the plugin's log in the app after a sign-in, requests included. Look for `[redacted]` where you expect a secret and for nothing readable. |
| The build finds no banned code | Run `golpo-plugin build`. It exits 0 with no `build.eval`, `build.banned-import` or `build.dynamic-import`. |
| The package passes validation | Run `golpo-plugin validate`. |
| `signOut` removes every key that grants access | Sign in and out in a test and read `host.secureStorage` afterwards. |

The publishing guide, `guides/publishing.md`, covers signing and the review checklist. The troubleshooting guide, `guides/troubleshooting.md`, has an entry for each error code.

## What the sandbox does not block

The engine still has `eval` and `Function` among its globals, and they run. Only `golpo-plugin build` refuses them. Do not use them. Do not rely on the sandbox to stop a bundle that was built another way.
