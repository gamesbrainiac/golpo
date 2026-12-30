---
title: Troubleshooting
targets: "1.4"
---

# Troubleshooting

This guide helps you find out why a [plugin](glossary.md#plugin) fails. It covers the SDK commands, the harness output, the plugin log and every error code. The codes are listed in [the error code reference](../reference/errors.md). Each entry here gives the cause and the fix. The reference gives the full behaviour of each code.

## Find the problem

Start with the symptom. Run the command in the second column first.

| Symptom | First thing to check |
| --- | --- |
| `validate` prints problems | Fix each `manifest.` code it prints, then run `validate` again. |
| `build` fails | Run `validate` first. A bad manifest stops the build. |
| `test --conformance` reports a FAIL | Read the detail under the failed check, then fix the plugin. |
| `verify` rejects a package | Read the `package.` or `manifest.` code it prints. |
| `verify` says the package is unsigned | Run `sign` on the package, or give `--allow-unsigned` if that is intended. |
| The app shows an error | Find the code in the entries below. |
| The plugin stopped working | Check for `plugin-fault` entries. Five faults in 10 minutes suspend the plugin. |
| A call fails and you do not know which request failed | Read the request log. See [Read the request log](#read-the-request-log). |

## Debug in this order

Run each step in the plugin folder. Fix the first step that fails before you go on.

1. Check the [manifest](glossary.md#manifest) with `golpo-plugin validate`. It prints each problem on its own line.
2. Build the bundle with `golpo-plugin build`. The build runs `validate` first.
3. Test the plugin with `golpo-plugin test --conformance`. The suite uses your fixtures and no network.
4. Make the package with `golpo-plugin pack`. Then check it with `golpo-plugin verify`.
5. Install the package in the app. Read the message the app shows, and the plugin log. Open "Failed requests" first. See [Read the request log](#read-the-request-log).

The security guide, `guides/security.md`, explains the [sandbox](glossary.md#sandbox) limits behind many `plugin-fault` reasons.

## Read the harness output

`golpo-plugin test --conformance` runs your plugin in the same engine and with the same limits as the app. It prints one line for each check, under the [capability](glossary.md#capability) it belongs to. Each line starts with `PASS`, `FAIL` or `SKIP`. A failed check prints its detail lines below it, each starting with `-`. A warning starts with `warning:`. Warnings do not fail the run.

```text
search
  FAIL  search.result-shape  ...
        - ...
```

The last line is the summary. It says `Conformant` or `Not conformant`, and counts the checks.

- Add `--json` to get the same report as JSON for a tool.
- Add `--fixtures <dir>` to use another folder of `host.fetch` answers.
- Exit code 0 means every check passed. Exit code 1 means a check failed. Exit code 2 means the suite could not run, for example because the manifest is invalid.

The report does not print the entries of `host.log`. A failed check does print the requests that the plugin made in it. See [Read the request log](#read-the-request-log).

## Read host.log

Your plugin writes to its log with `host.log.debug`, `host.log.info`, `host.log.warn` and `host.log.error`. Each call writes one entry at that level. A string message is kept as it is. Any other message is written as JSON text.

- A message is cut to 2000 characters. The `fields` object is dropped when it is larger than 4000 characters or is not an object.
- The host redacts registered secrets from every entry. It does this before it saves an entry, and again when it exports the log.
- Use `warn` for a problem your plugin handled, and `error` for a failure. Use `debug` for details while you trace a bug.

The reference page for `host.log` lists the signatures and limits.

## The per-plugin log viewer

Each plugin has a log screen in the app. Open Settings, then Plugins, then the plugin, then "Activity log". It lists the messages of `host.log` and the requests of the plugin, with their level, time and [entry point](glossary.md#entry-point). Secrets are redacted in the list, in a copy and in an export. The harness keeps log entries in memory for your tests. The next section covers the requests.

## Read the request log

Golpo writes one entry to the plugin's activity log for every network request made for the plugin. When a plugin does not work, read this log before you change code. It tells you what the plugin asked for, what came back and, for a request that failed, where it stopped and why.

### Find it in the app

Open Settings, then Plugins, then the plugin, then "Activity log". The choices at the top narrow the list:

- "All" lists every entry.
- "Requests" lists the requests only.
- "Failed requests" lists the requests that were refused, got no usable answer or got a status of 400 and up. A request that was cancelled is not listed. The count of each choice is in its label.

Tap an entry to see all its details. "Copy entry" copies them as text. "Log options" is closed at first. Under it are three things:

- "Detailed log" adds headers and the beginning of the contents to each new request of the plugin. It is off at first, it ends by itself after 24 hours, and it covers `host.fetch` only. Turn it on, let the plugin try again, then read the new entry.
- "Export log" saves every entry to a text file, also those not listed now. When the log holds contents from the detailed log, the app first warns that they may hold personal data.
- "Clear log" removes all messages and requests of this plugin after you confirm. The plugin, its settings and the user's books stay as they are.

The log keeps the newest 500 request entries of a plugin, apart from the plugin's own messages. Equal requests directly after each other are one entry, which ends with "(3 times in a row)".

### What an entry says

An entry holds:

- the method and the address;
- the purpose: a request of the plugin, a sign-in, a cover, a sample, an audiobook file or a text file;
- the call and the entry point that made the request, such as "Call 12, getDetails";
- the status of the answer, the content type, the bytes sent and received, and the time it took;
- for a redirect, its number after the first address;
- for a failure, where it ended and why.

The stage is one of these: refused by a rule, name lookup, connection, securing the connection, waiting, reading, size limit or cancelled. A request whose time ran out while it waited for a free place has the stage queue.

"Codes for the developer" shows the stage and the cause, such as `refused, host-not-in-manifest`.

A server that answers with an error status did answer. Its entry has a status and no stage, and its level is a warning.

Downloads of audiobook and text files show less. Each file is one entry, and its redirects are not entries of their own. The entry shows the host, the file extension and the names of the address parameters, never the path or a parameter value. A refused redirect is explained in the entry of the file. A sample is a file and follows the same rule.

### Common causes

| What the entry says | Cause | What to do |
| --- | --- | --- |
| "nothing was sent" and "`cdn.example.net` is missing from permissions.network" (stage `refused`, cause `host-not-in-manifest`) | The plugin asked for a host, or was redirected to one, that the manifest does not list. | List the host in `permissions.network`, or use `"*"`. See the worked example below. In the app the entry also names the switch "Allow any website", which helps one user until you publish an update. See [When the user allows any website](security.md#when-the-user-allows-any-website). |
| "The time for a request (20 s) ran out while waiting for the answer" (stage `waiting`, cause `timeout`) | The server took longer than the limit of one fetch, 20 seconds in all, redirects and queueing included. | Ask the service for less, or for smaller pages. Do not make requests in a loop. See [`fetchDeadlineMs`](../reference/limits.md#fetchdeadlinems). |
| Status 401 or 403: "The server wants a valid sign-in or key" or "does not allow this request" | The key or session is missing, expired or wrong. | Check the header or parameter that carries it. Read the detailed log for the headers that were sent. Throw `auth-required` when the user must sign in again. |
| Status 404: "The server has nothing at this address" | The address is wrong, or the item is gone. | Compare the address with the service's documentation. Throw `not-entitled` with the reason `not-found` when the item is gone. |
| Status 429: "The server got too many requests and asks to wait" | The service is limiting requests. | Throw `rate-limited` with `retryAfterSeconds`. Make fewer requests. |
| Stage `size`: "The answer was larger than Golpo allows" (cause `response-too-large`) | The answer is larger than the limit of one fetch, or larger than a value may be when it crosses into the sandbox. See [`fetchMaxResponseBytes`](../reference/limits.md#fetchmaxresponsebytes). | Ask for a page or a field list. Never fetch a whole catalogue. Give files in a download descriptor. |
| Stage `lookup`, `connect` or `tls` (causes `dns-failed`, `connect-failed`, `tls-failed`) | The service is down, the name is wrong, or its certificate is not valid. Nothing was sent. | Open the address in a browser. Check the spelling of the host. |
| In `golpo-plugin test`: "No fixture answers this request" (cause `no-fixture`) | The plugin made a request that no fixture answers. The harness never uses the network. | Add a fixture for it, or fix the address. The entry names the nearest fixture and what differs, when one does. |

### A worked example: a refused CDN host

A plugin fetches a cover from `cdn.example.net` in `getDetails`. Its manifest lists only `books.example.org`. The call fails with `network` and the reason `domain-not-allowed`. That reason does not say which host was refused.

Open the "Activity log" of the plugin and choose "Failed requests". One entry is listed. Its row says "Refused by Golpo". Open it and use "Copy entry". Among other lines, the copy holds:

```text
Golpo plugin log entry: org.example.myplugin
Address: https://cdn.example.net/covers/dune.jpg
Status: Nothing was sent (Refused by Golpo)
Cause: cdn.example.net is missing from permissions.network
Method: GET
Purpose: Request of the plugin
Asked in: Call 12, getDetails
Where it ended: Golpo refused it before anything was sent
Codes for the developer: refused, host-not-in-manifest
```

`golpo-plugin test --conformance` shows the same cause. The failed check lists the requests that the plugin made in it:

```text
  FAIL  search.result-shape    Every result passes the app's contract validators (a rejection fails, dropped fields warn)
        - getDetails (details of dune) ended with a network error ("The URL is not on this plugin's network allowlist") instead of a result, so its result could not be checked: make the sample call succeed (fixtures, or the samples in conformance.json)
        requests in this check (4):
          1. [info] GET https://books.example.org/search?q=dune, status 200, 70 bytes
          2. [info] GET https://books.example.org/search?q=dune, status 200, 70 bytes
          3. [info] GET https://books.example.org/books/dune, status 200, 113 bytes
          4. [error] GET https://cdn.example.net/covers/dune.jpg, nothing was sent [refused: host-not-in-manifest]
             cdn.example.net is missing from permissions.network
```

There are two ways to fix it.

1. **List the host.** Add `cdn.example.net` to `permissions.network` in `manifest.json`, and to the `permissions` of `definePlugin` in `src/index.ts`. Build again. The user reads the host before the install. An update that adds a host asks the user again. This is the better way when you know the host.
2. **Use `"*"`.** Add `"*"` to `permissions.network` and set `apiVersion` to `1.3` or later. The plugin may then reach any public website. The user reads "Can contact any website" before the install and again at each update that adds it. Use it only when the service gives out file links on hosts that you cannot list. See [Contact any website](security.md#contact-any-website).

Either way, the test needs a fixture for the new request. The next run of `golpo-plugin test --conformance` fails the check `bundle.fixtures`, and the request log says why:

```text
  FAIL  bundle.fixtures      Every host.fetch request the plugin makes is answered by a recorded fixture
        - no fixture answers GET https://cdn.example.net/covers/dune.jpg: record one with the SDK's record mode, or add it to the plugin's fixtures directory (the suite never reaches the network)
        requests in this check (4):
          ...
          4. [error] GET https://cdn.example.net/covers/dune.jpg, nothing was sent [refused: no-fixture]
             No fixture answers this request: none of the 2 fixtures has this host and path
```

Add the fixture and the check passes. In the app, the same request now has a status and the plugin gets its answer.

### Read the requests in your own tests

`MockHost` keeps a log of the requests of the plugin under test. Read it from the `requestLog` of the host. Its entries have the fields of the app's entries. Each has `kind`, `v`, `purpose`, `method`, `url`, `status`, `sent`, `received` and `level`, and a failed one has `stage`, `cause` and `detail`. It adds `seq` and `time`. The harness has no real clock, so there is no duration, and it never holds headers or contents. The harness makes only the purpose `fetch`. Secrets are replaced by `[REDACTED]`.

- `requestLog.entries` lists the entries, oldest first.
- `requestLog.lines()` lists them as the lines of the output above.
- `requestLog.after(seq)` lists the entries after `seq`. Take `requestLog.lastSeq` before a call to get the entries that one call made.

The types of the harness are not part of the plugin types that the docs samples compile against, so the sample below is an excerpt. This test code, which runs outside the sandbox, lists the requests that never left the device, each with its cause:

```ts illustrative
const refused = mockHost.requestLog.entries
  .filter((entry) => entry.stage === 'refused')
  .map((entry) => `${entry.url}: ${entry.cause}`);
// ['https://cdn.example.net/covers/dune.jpg: host-not-in-manifest']
```

Here `mockHost` is the `MockHost` of your test, after the plugin ran. Compare `refused` with `[]` in the test. A test that fails with `network` then names the host. For the example above, `mockHost.requestLog.lines()` returns:

```text
[info] GET https://books.example.org/books/dune, status 200, 113 bytes
[error] GET https://cdn.example.net/covers/dune.jpg, nothing was sent. cdn.example.net is missing from permissions.network [refused: host-not-in-manifest]
```

## Check the package with validate and verify

`golpo-plugin validate [path]` checks `manifest.json` only. It takes a plugin folder or a manifest file. It prints each problem as `<code>  <field>: <detail>`. It exits with 0 when the manifest is valid. It exits with 1 when it has problems, and with 2 on a usage error.

```sh
golpo-plugin validate path/to/plugin
```

```text
manifest.missing-field  version: required field is missing
manifest.invalid-field  id: must be reverse-DNS: lowercase letters, digits and hyphens in dot-separated segments, such as org.example.plugin [Bad Id]
```

`golpo-plugin verify <file.golpo | directory>` runs the app's package checks. It checks the files, the hashes and the signature, in the app's order. It prints the codes the app would print. The API version checks of the app are not part of `verify`. It exits with 0 only when the app would accept the package and the package is signed.

```text
package.bundle-missing  bundle.js: the bundle named by the manifest is not beside it (run golpo-plugin build)
```

`verify` prints the key id of a signed package. It does not print a [trust level](glossary.md#trust-level). The app gives `first-party` only to keys in its own trust store.

## Troubleshooting table

Each code has one table row and one entry below. A run-time code comes from the host when a host call fails. A validation code comes from `validate`, `pack`, `verify` or the app's installer.

| Code | Kind |
| --- | --- |
| `auth-required` | run-time |
| `not-entitled` | run-time |
| `rate-limited` | run-time |
| `network` | run-time |
| `plugin-fault` | run-time |
| `manifest.malformed` | validation |
| `manifest.invalid-encoding` | validation |
| `manifest.duplicate-key` | validation |
| `manifest.missing-field` | validation |
| `manifest.invalid-field` | validation |
| `manifest.unknown-capability` | validation |
| `manifest.invalid-permission` | validation |
| `manifest.inconsistent-permissions` | validation |
| `manifest.invalid-setting` | validation |
| `package.unexpected-entry` | validation |
| `package.unsafe-path` | validation |
| `package.too-large` | validation |
| `package.unreadable` | validation |
| `package.hash-mismatch` | validation |
| `package.hash-missing` | validation |
| `package.bad-signature` | validation |
| `package.signature-unavailable` | validation |
| `package.api-too-new` | validation |
| `package.api-unsupported` | validation |
| `package.bundle-other-host` | validation |
| `package.bundle-path-invalid` | validation |
| `package.bundle-missing` | validation |

### Run-time codes

### `auth-required`

Cause: the account needs the user to sign in. The reason `cancelled` means the user closed the sign-in sheet. The reason `sign-in-unavailable` comes from the host, so your plugin cannot change it. The reason `sign-in-during-acquire` means that `acquire` called `host.auth.openSignIn`, which the host refuses. This is not a fault.

Fix: ask the user to sign in again. In `acquire`, throw `auth-required` before you charge: the app then offers the sign-in and asks for a new confirmation. Check that the plugin declares the `account` capability, which `host.auth.openSignIn` needs.

### `not-entitled`

Cause: the user does not own the title, or the store no longer lists it. Set the reason `not-found` when the store no longer lists the title. This is not a fault.

Fix: check that the store still lists the title. Throw this code only for those cases.

### `rate-limited`

Cause: the store is limiting requests. The host waits before it calls the same entry point again. This is not a fault.

Fix: set `retryAfterSeconds` to the number of seconds the store asks you to wait. The host rounds it up and caps it at 3600. The host drops a negative or non-finite value.

### `network`

Cause: the plugin could not reach its service. Reasons such as `domain-not-allowed`, `insecure-scheme`, `dns-failed`, `tls-failed` and `timeout` come from the host. This is not a fault.

Fix: check that the host of the URL is in `permissions.network` in the manifest. Check that the URL uses HTTPS and that the service is up. The reference lists every reason. When the service picks hosts that you cannot list, see [Contact any website](security.md#contact-any-website).

### `plugin-fault`

Cause: the plugin broke the contract or a sandbox limit. The reason tells you which. For example, `invalid-output` means the host refused a result. `invalid-descriptor` means the host refused a download or text [descriptor](glossary.md#descriptor). `cpu-limit` and `memory-limit` mean the call used too much. `exception` means a thrown value that is not a `host.PluginError`.

Fix: read the reason, then fix the code it points to. Five faults within 10 minutes suspend the plugin.

### Manifest codes

### `manifest.malformed`

Cause: the JSON has a syntax error, or the top level is not one object.

Fix: open `manifest.json` in an editor that checks JSON. Fix the syntax error that `validate` names.

### `manifest.invalid-encoding`

Cause: the file is not valid UTF-8 text, or it starts with a byte order mark.

Fix: save `manifest.json` as UTF-8 without a byte order mark.

### `manifest.duplicate-key`

Cause: one object in the manifest has the same key twice. The app refuses this, because two readers could pick different values.

Fix: remove the repeated key that `validate` names, and keep one value.

### `manifest.missing-field`

Cause: a required field is missing. `validate` names the field.

Fix: add the field. The reference for the manifest lists the required fields.

### `manifest.invalid-field`

Cause: a field is present, but its value is not valid. The value may have the wrong type, a bad format, or a value out of range.

Fix: change the field to a valid value. The detail text says what is wrong.

### `manifest.unknown-capability`

Cause: the manifest declares a capability that this [host API](glossary.md#host-api) version does not have.

Fix: use one of `search`, `source`, `account`, `metadata`, `progress-sync` or `texts`. Check the spelling.

### `manifest.invalid-permission`

Cause: a network entry is not allowed. `validate` names the entry and a problem, such as `ip-literal`, `public-suffix` or `single-label`. The reference lists every problem.

Fix: declare a host name such as `books.example.org`, or a wildcard such as `*.example.org` that is not a public suffix. Do not use an IP address, a URL, a port or a path. The problem `any-host-needs-newer-api` means that `"*"` needs `apiVersion` `1.3` or later.

### `manifest.inconsistent-permissions`

Cause: the permissions do not match the capabilities. For example, only a plugin with the `account` capability may declare sign-in hosts.

Fix: add the missing capability or permission, or remove the one that does not belong.

### `manifest.invalid-setting`

Cause: a setting in the manifest is not valid. It may have a bad key, or the manifest may declare more settings than are allowed.

Fix: fix the setting that `validate` names, or remove it.

### Package codes

### `package.unexpected-entry`

Cause: the package holds a file that a plugin package may not hold, or too many entries. A package holds only the manifest, the bundle, the icon and the signature.

Fix: run `golpo-plugin pack` again. Do not add files to the archive by hand.

### `package.unsafe-path`

Cause: a file path leaves the plugin folder, is absolute, or is a symbolic link.

Fix: keep every file inside the plugin folder. Replace the symbolic link with the real file.

### `package.too-large`

Cause: the package, one of its files, or the files together are larger than the limits allow.

Fix: make the bundle smaller by removing unused code. Shrink the icon. Build and pack again.

### `package.unreadable`

Cause: the file or folder does not exist, is not a plugin package, is damaged, or cannot be read.

Fix: check the path and the file permissions. Pack the plugin again if the package is damaged. Download it again if it came from somewhere else.

### `package.hash-mismatch`

Cause: the bundle or the icon does not match the SHA-256 hash in the manifest. The file changed after the hash was written.

Fix: run `golpo-plugin build` to write the bundle hash again. For the icon, correct `icon.sha256`, or remove it. Then pack and sign the plugin again.

### `package.hash-missing`

Cause: the manifest does not give the SHA-256 hash of the bundle, or of the icon. The app cannot check the file without it.

Fix: run `golpo-plugin build`. `golpo-plugin pack` fills in a missing icon hash.

### `package.bad-signature`

Cause: the signature is malformed, does not verify for the key in the manifest, or the key id is not well formed. The package may have changed after it was signed.

Fix: sign the package again after your last change. Use `golpo-plugin pack --sign` or `golpo-plugin sign`. Check that `keyId` in the manifest is the id of that key.

### `package.signature-unavailable`

Cause: the app could not check the signature right now. For example, it could not get the signing keys. The package is not wrong.

Fix: try again later, when the device is online.

### `package.api-too-new`

Cause: the manifest asks for a host API version that this host or tool does not support.

Fix: update the SDK or the app. Or set `apiVersion` to a version the host supports.

### `package.api-unsupported`

Cause: the manifest asks for a host API major version that the host no longer supports.

Fix: port the plugin to the current host API, and set `apiVersion` to the current version.

### `package.bundle-other-host`

Cause: the manifest points the bundle at a URL on another site. A plugin must ship its code in the package.

Fix: set the bundle `file` to the name of a file in the package. Then run `golpo-plugin build`.

### `package.bundle-path-invalid`

Cause: the manifest names the bundle file in a way that is not allowed. The name may hold a folder, leave the package, or use an unsupported name.

Fix: use a plain file name with no folder, such as `bundle.js`.

### `package.bundle-missing`

Cause: the bundle file that the manifest names is not beside the manifest.

Fix: run `golpo-plugin build`, then check that the manifest names the file the build wrote.

## FAQ

### Why does validate pass, but the app rejects my plugin?

`validate` checks only `manifest.json`. The app also checks the bundle, the icon, the hashes and the signature. Run `golpo-plugin verify` on the package to see the app's checks.

### Why is my plugin shown as unverified?

Only a key in the app's trust store makes a plugin `first-party`, and you cannot add a key there. Your plugin is `unverified` either way. Sign it anyway, because the app pins the key. Then only you can update the plugin.

### Which edition of the app installs my plugin?

Both. The store edition and Golpo Open install a plugin from a file, a link or a repository address, with the same checks and warnings. See [publishing](publishing.md#which-edition-your-listeners-need).

### Why does sign-in work in one edition only?

Each edition has its own callback address, and the store probably knows only one of them. Register both. See [the callback address](account.md#the-callback-address).

### Does `pack` warn about an unsigned plugin?

Yes. `pack` writes an unsigned package and prints a warning. Give `--allow-unsigned` when an unsigned package is what you want. The warning goes away.

### Why does `sign` refuse my key file?

The key file can be read or written by other users. `sign` prints the `chmod 600` command that fixes it. It never prints key material.

### What does `golpo-plugin test` run?

`golpo-plugin test` runs the conformance suite, the only suite there is. `golpo-plugin test --conformance` does the same.

### Why does the conformance suite ask for a fixture?

The suite never uses the network, also when the plugin declares `"*"`. Each `host.fetch` request must have a fixture in the `fixtures/` folder. A request with no fixture rejects the call with `plugin-fault` and the reason `no-fixture`.

### Does a reason that my plugin sets always reach the app?

No. The host keeps only some reasons that a plugin sets. It drops the others. The reference lists which reasons a plugin may set for each code.

### Does `rate-limited` count toward suspension?

No. Only `plugin-fault` counts toward suspension. The host suspends a plugin after five faults in 10 minutes.

### Why did `build` keep my signature and warn me?

A signature file sat beside the manifest, and the bundle hash changed. The build keeps the file and warns that it is stale. Run `golpo-plugin sign` again.

### Where can I read more?

The error code reference lists each code and the host behaviour. The security guide is at `guides/security.md`. The publishing guide is at `guides/publishing.md`.
