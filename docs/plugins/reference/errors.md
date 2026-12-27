---
title: Error code reference
targets: "1.3"
---

# Error code reference

> This page is generated from `packages/plugin_sdk/types/host.d.ts` by `npm run docs:gen:errors`. Do not edit it by hand: change the source and run the command again.

The run-time codes come from `types/host.d.ts` and from the host API document in the Golpo repository. The validation codes come from the SDK's own validator.

This page lists every error code in host API 1.3, in two families. Run-time codes are the `code` of a `host.PluginError`: your plugin throws them and the host reports them when a host call fails. Validation codes are the codes that `golpo-plugin validate`, `pack` and `verify` and the app's installer report about a plugin package. Each code has its meaning, what the host does and how to fix it. The troubleshooting guide (`guides/troubleshooting.md`) has an entry for each code.

## Run-time error codes

A plugin reports a failure with `throw host.PluginError(code, message, options)`. See [`host.PluginError`](host-api.md#hostpluginerror) for the constructor and its members. The table shows what the host does for each code. The next sections show which reasons you may set and what each reason means.

### Codes and host behaviour

| Code | Host behaviour | Reasons a plugin may set | Retry hint (`retryAfterSeconds`) |
| --- | --- | --- | --- |
| `auth-required` | The account is shown as needing sign-in. Not a fault | `cancelled` | Ignored. |
| `not-entitled` | The user does not own the title, or it is gone. Not a fault | `not-found` | Ignored. |
| `rate-limited` | The host waits before calling the same entry point of this plugin again (default 60 seconds, at most 3600), answering `rate-limited` reason `back-off` meanwhile. Other entry points and plugins are not affected. A success lifts it. Nothing else is spaced. Not a fault | None. The host drops any reason you give. | Honoured. |
| `network` | The plugin could not reach its service. Not a fault | None. The host drops any reason you give. | Ignored. |
| `plugin-fault` | The plugin broke the contract or the sandbox limits. It counts toward suspension | None. The host drops any reason you give. | Ignored. |

The host counts `plugin-fault` toward suspension and no other code. It suspends a plugin after 5 faults within 10 minutes (`pluginFaultSuspendThreshold` and `pluginFaultWindowMs` in `policy/limits.json`).

### Reasons a plugin may set and reasons only the host sets

A `reason` tells apart the causes of one code. The host keeps a reason on an error that your plugin made only when it is in the second column below. It drops every other reason you give. The host also makes the reasons of the second column itself. The reasons in the third column come only from the host: you see them on an error from a host call, and you may rethrow that error.

| Code | A plugin may set | Only the host sets |
| --- | --- | --- |
| `auth-required` | `cancelled` | `sign-in-unavailable` |
| `not-entitled` | `not-found` | none |
| `rate-limited` | none | `secure-storage-locked`, `queue-full`, `queue-wait`, `back-off`, `sign-in-busy` |
| `network` | none | `offline`, `insecure-scheme`, `domain-not-allowed`, `address-not-allowed`, `response-too-large`, `too-many-redirects`, `dns-failed`, `connect-failed`, `tls-failed`, `timeout`, `protocol-error`, `aborted`, `invalid-json` |
| `plugin-fault` | none | `invalid-request`, `invalid-argument`, `storage-quota`, `host-error`, `secure-storage-unavailable`, `host-call-limit`, `invalid-descriptor`, `unsupported-cipher`, `invalid-output`, `invalid-method`, `sign-in-domain-not-allowed`, `exception`, `cpu-limit`, `timeout`, `memory-limit`, `output-limit`, `missing-entry-point`, `runtime-error` |

The doc comment of the constructor in `types/host.d.ts` says: `host.PluginError(code, message?, options?)`: call it with or without `new` and throw the result. Only the reasons a plugin may use are accepted: `cancelled` for `auth-required` and `not-found` for `not-entitled`; any other reason is dropped by the host. A thrown value that is not a `PluginError`, and `plugin-fault`, are reported as a fault with reason `exception`. At run time a `code` that is not a string, a `message` that is neither a string nor `undefined`, or options that are not an object make the constructor throw a `TypeError`.

This page describes what the host does today. The host does not keep a reason that the second column does not allow, such as a reason on `rate-limited` or `network`. A caller sees the code without it. A thrown `plugin-fault` is not kept as it is: the host reports a fault with the reason `exception`. Rely on the code, and on the reasons of the second column.

### The retry hint

Seconds before the host calls the same entry point again. Negative and non-finite values are dropped. Seconds to wait; the host honours it only for `rate-limited` (rounded up, at most 3600, `maxPluginRetryAfterSeconds`).

Limits named above, from `policy/limits.json`:

- `maxPluginRetryAfterSeconds`: 3600 seconds

### Reasons of each code

Each table lists the reasons of one code. A reason can have the same name under two codes, such as `timeout`; the code decides what it means.

#### `auth-required`

The account is shown as needing sign-in. Not a fault.

| Reason | Set by | Meaning |
| --- | --- | --- |
| `cancelled` | Plugin or host | The user closed the sign-in sheet, or the call ended while it was open |
| `sign-in-unavailable` | Host only | No sign-in sheet could be shown |

#### `not-entitled`

The user does not own the title, or it is gone. Not a fault.

| Reason | Set by | Meaning |
| --- | --- | --- |
| `not-found` | Plugin or host | The store no longer lists the title |

#### `rate-limited`

The host waits before calling the same entry point of this plugin again (default 60 seconds, at most 3600), answering `rate-limited` reason `back-off` meanwhile. Other entry points and plugins are not affected. A success lifts it. Nothing else is spaced. Not a fault.

| Reason | Set by | Meaning |
| --- | --- | --- |
| `secure-storage-locked` | Host only | The keychain is locked. Retry after 60 seconds |
| `queue-full` | Host only | With one call running, 4 more may wait (`pluginMaxQueuedCalls`). A further call fails. The retry hint is 1 second (`pluginQueueRetryAfterSeconds`) |
| `queue-wait` | Host only | A call waited in the queue longer than 60 seconds (`pluginQueueWaitLimit`) |
| `back-off` | Host only | The host has not called this entry point again yet, after an earlier `rate-limited` answer |
| `sign-in-busy` | Host only | Another sign-in sheet is open. Retry after 1 second |

#### `network`

The plugin could not reach its service. Not a fault.

| Reason | Set by | Meaning |
| --- | --- | --- |
| `offline` | Host only | The device has no connection (no DNS lookup or connection is made) |
| `insecure-scheme` | Host only | The URL is not HTTPS |
| `domain-not-allowed` | Host only | The URL or a redirect is not on the allowlist |
| `address-not-allowed` | Host only | The host name resolved to an address that is not allowed |
| `response-too-large` | Host only | The body or the response head is over its limit |
| `too-many-redirects` | Host only | More than 5 redirects |
| `dns-failed` | Host only | The host name could not be resolved |
| `connect-failed` | Host only | No vetted address accepted a connection |
| `tls-failed` | Host only | The TLS handshake or certificate check failed |
| `timeout` | Host only | A phase or the 20 second deadline expired |
| `protocol-error` | Host only | The server sent an invalid response |
| `aborted` | Host only | The request was cancelled |
| `invalid-json` | Host only | A `responseType: "json"` body is not valid JSON |

#### `plugin-fault`

The plugin broke the contract or the sandbox limits. It counts toward suspension.

| Reason | Set by | Meaning |
| --- | --- | --- |
| `invalid-request` | Host only | A `host.fetch` argument or header is not valid |
| `invalid-argument` | Host only | A `host.storage`, `host.secureStorage` or `host.settings` argument is not valid |
| `storage-quota` | Host only | A storage quota or entry limit would be exceeded |
| `host-error` | Host only | A host store failed. The message is generic |
| `secure-storage-unavailable` | Host only | No secure store on this device |
| `host-call-limit` | Host only | The call has more than 64 host requests in flight (`maxHostCallsInFlight`) |
| `invalid-descriptor` | Host only | A download or text descriptor was refused |
| `unsupported-cipher` | Host only | A content key uses a scheme the host does not support |
| `invalid-output` | Host only | An entry point result was refused |
| `invalid-method` | Host only | `acquire` was called with a method other than the confirmed one (the plugin is not called) |
| `sign-in-domain-not-allowed` | Host only | `host.auth.openSignIn` was given a URL that is not `https` on a `permissions.signIn` host (no sheet opens) |
| `exception` | Host only | A thrown value that is not a valid `PluginError` |
| `cpu-limit` | Host only | The call used more than 2 seconds of CPU |
| `timeout` | Host only | The call exceeded its wall-clock deadline |
| `memory-limit` | Host only | The heap limit (64 MiB) was reached |
| `output-limit` | Host only | A value crossing the bridge is over a limit on its size, depth or array items |
| `missing-entry-point` | Host only | The bundle does not export a declared entry point |
| `runtime-error` | Host only | The plugin runtime failed |

## Validation error codes

These codes come from the package check that the SDK and the Golpo app share. `golpo-plugin validate` prints each problem as `<code>  <field>: <detail>`. The app shows the message in the last column of the tables. Every code means the plugin is not installed, except `package.signature-unavailable`, where the check could not run and you may try again.

### Codes that start with `manifest.`

| Code | Meaning | How to fix it | What the app tells the user |
| --- | --- | --- | --- |
| `manifest.malformed` | The manifest is not a JSON object that the app can read: the JSON has a syntax error, or the top level is not an object. | Open manifest.json in an editor that checks JSON. Fix the syntax error that `golpo-plugin validate` names, and make sure the file is one JSON object. | The plugin manifest could not be read. The plugin file is damaged or not a Golpo plugin. |
| `manifest.invalid-encoding` | The manifest bytes are not valid UTF-8 text. | Save manifest.json as UTF-8 without a byte order mark. Do not edit it with a tool that writes another encoding. | The plugin manifest is not valid text. The plugin file is damaged. |
| `manifest.duplicate-key` | The manifest has the same key twice in one object. The app refuses it because two readers could pick different values. | Remove the repeated key from the object that the error names, and keep one value. | The plugin manifest repeats an entry, so it is ambiguous and was rejected. |
| `manifest.missing-field` | A required manifest field is absent. The error names the field. | Add the field that the error names. The manifest reference lists every field and says which are required. | The plugin manifest is missing a required entry. |
| `manifest.invalid-field` | A manifest field is present but its value is not valid: a wrong type, a bad format, a value out of range or an unsafe file name. | Change the field that the error names to a valid value. The detail text says what is wrong, and the manifest reference gives the rule for the field. | The plugin manifest has an entry that is not valid. |
| `manifest.unknown-capability` | The manifest declares a capability that this host API version does not have. | Use one of the capabilities in the entry points reference: search, source, account, metadata, progress-sync or texts. Check the spelling. | The plugin asks for an ability this version of Golpo does not offer. |
| `manifest.invalid-permission` | A network permission entry is not allowed. The error names the entry and a problem from the table of network entry problems. | Declare a plain host name such as `books.example.org`, or a wildcard such as `*.example.org` that is not on a public suffix. Do not use an IP address, a URL, a port or a path. | The plugin asks for network access that Golpo does not allow. |
| `manifest.inconsistent-permissions` | The permissions do not match the capabilities. For example, only a plugin with the account capability may declare sign-in hosts. | Make the permissions and the capabilities agree. Add the missing capability or permission, or remove the one that does not belong. | The plugin's permissions do not match the abilities it declares. |
| `manifest.invalid-setting` | A setting that the manifest declares is not valid, for example it has a bad key, or the manifest declares more settings than are allowed. | Fix the setting that the error names, or remove it. The manifest reference gives the rules for settings. | The plugin declares a setting that is not valid. |

### Codes that start with `package.`

| Code | Meaning | How to fix it | What the app tells the user |
| --- | --- | --- | --- |
| `package.unexpected-entry` | The package archive has a file that a plugin package may not have, or too many entries. A package holds only the manifest, the bundle, the icon and the signature. | Build the package again with `golpo-plugin pack`. Do not add files to the archive by hand. | The plugin package contains files it is not allowed to contain, so it was rejected. |
| `package.unsafe-path` | A file path in the package, or a file that you pack, is unsafe: it leaves the plugin folder, is absolute, or is a symbolic link. | Keep every file inside the plugin folder. Replace a symbolic link with the real file, and use plain relative names. | The plugin package contains an unsafe file path, so it was rejected. |
| `package.too-large` | The package, one of its files or the files together are larger than the package limits allow. | Make the bundle smaller: remove unused code and dependencies, and shrink the icon. Run the build again and check the size. | The plugin package is larger than Golpo allows. |
| `package.unreadable` | The tool or the app could not open or read the file or folder: it does not exist, is not a plugin package, is damaged, or cannot be read. | Check the path and the file permissions. Run `golpo-plugin pack` again if the package is damaged, and download it again if it came from somewhere else. | The plugin package could not be opened. The file is damaged or not a Golpo plugin. |
| `package.hash-mismatch` | The bundle or the icon does not match the SHA-256 hash that the manifest gives. The file changed after the hash was written. | Run `golpo-plugin build` to build the bundle again and write its hash into the manifest. For the icon, correct `icon.sha256` or remove it, and `golpo-plugin pack` fills it in. Then pack and sign the plugin again. | The plugin's code does not match what its manifest promises. It may have been tampered with and should not be trusted. |
| `package.hash-missing` | The manifest does not give the SHA-256 hash of the bundle or the icon, so the app cannot check the file. | Run `golpo-plugin build`, which writes the bundle hash into the manifest. `golpo-plugin pack` fills a missing icon hash. | The plugin does not say what its code should look like, so it cannot be checked and was rejected. |
| `package.bad-signature` | The package has a signature that is malformed or does not verify for the key in the manifest, or the key id is not well formed. The package may have been changed after it was signed. | Sign the package again with your key after the last change to any file, with `golpo-plugin pack --sign` or `golpo-plugin sign`. Check that `keyId` in the manifest is the id of that key. | This plugin could not be verified and should not be trusted. Its signature does not match, so it may have been changed after it was published. |
| `package.signature-unavailable` | The app could not check the signature right now, for example because it could not get the signing keys. | Nothing is wrong with the package. Try again later, when the device is online. | The plugin's signature could not be checked right now. Try again later. |
| `package.api-too-new` | The manifest asks for a host API version that is newer than this host or tool supports. | Update the app or the SDK. Or set `apiVersion` in the manifest to a version that the host supports. | This plugin needs a newer version of Golpo. Update the app to use it. |
| `package.api-unsupported` | The manifest asks for a host API major version that the host no longer supports. | Port the plugin to the current host API and set `apiVersion` to the current version. | This plugin was made for an older version of Golpo's plugin system and no longer works. Ask its author for an update. |
| `package.bundle-other-host` | The manifest points the bundle at a URL on another site. A plugin must ship its code inside the package. | Set the bundle `file` to the name of a file in the package, and build the plugin with `golpo-plugin build`. | The plugin points to code on another website, which Golpo does not allow. |
| `package.bundle-path-invalid` | The manifest names the bundle file in a way that is not allowed: a folder path, a path that leaves the package, or an unsupported name. | Use a plain file name with no folder, such as `bundle.js`, for the bundle in the manifest. | The plugin names its code file in a way Golpo does not allow. |
| `package.bundle-missing` | The bundle file that the manifest names is not in the package or the plugin folder. | Run `golpo-plugin build` so that the bundle exists, and check that the manifest names the file that the build wrote. | The plugin's code file could not be found. |
| `package.unpacked-disabled` | The store edition of the app was asked to install an unpacked plugin. The store edition installs only the plugins that come with it. | Install the plugin in the open edition of the app. A packed `.golpo` file does not help in the store edition. | Installing plugins from links isn't available in this version. |

### Problems of a network entry

`manifest.invalid-permission` names one of these problems for the entry that was refused.

| Problem | What is wrong with the entry |
| --- | --- |
| `empty` | The entry is empty. |
| `not-host-name` | The entry must be a host name only, without scheme, port, path, query, userinfo, escapes or spaces. |
| `ip-literal` | The entry is an IP address; declare a host name. |
| `local-name` | The entry is a local or special-use name, not a public host. |
| `single-label` | The entry is a single-label name, not a public host. |
| `public-suffix` | The entry is a public suffix shared by many owners; declare a host under it. |
| `wildcard-on-public-suffix` | The entry is a wildcard on a public suffix, which would cover hosts of many owners. |
| `bad-wildcard` | The entry may use * only as a whole leading label, as in *.example.org, or alone for any public website. |
| `any-host-needs-newer-api` | The entry (any public website) needs apiVersion 1.3 or later. |
| `invalid-host-name` | The entry is not a valid host name. |
| `duplicate` | The entry is declared more than once. |
