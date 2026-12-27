---
title: Troubleshooting
targets: "1.3"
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

## Debug in this order

Run each step in the plugin folder. Fix the first step that fails before you go on.

1. Check the [manifest](glossary.md#manifest) with `golpo-plugin validate`. It prints each problem on its own line.
2. Build the bundle with `golpo-plugin build`. The build runs `validate` first.
3. Test the plugin with `golpo-plugin test --conformance`. The suite uses your fixtures and no network.
4. Make the package with `golpo-plugin pack`. Then check it with `golpo-plugin verify`.
5. Install the package in the app. Read the message the app shows, and the plugin log.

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

The conformance report does not print plugin log entries. Read the log entries in the app, or use the log in your own tests.

## Read host.log

Your plugin writes to its log with `host.log.debug`, `host.log.info`, `host.log.warn` and `host.log.error`. Each call writes one entry at that level. A string message is kept as it is. Any other message is written as JSON text.

- A message is cut to 2000 characters. The `fields` object is dropped when it is larger than 4000 characters or is not an object.
- The host redacts registered secrets from every entry. It does this before it saves an entry, and again when it exports the log.
- Use `warn` for a problem your plugin handled, and `error` for a failure. Use `debug` for details while you trace a bug.

The reference page for `host.log` lists the signatures and limits.

## The per-plugin log viewer

Each plugin has a log screen in the app. Open Settings, then Plugins, then the plugin, then "Activity log". It lists the entries with their level, time and [entry point](glossary.md#entry-point). "Export log" saves them to a text file. Secrets are redacted in both. The harness keeps log entries in memory for your tests, and the conformance report does not show them.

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

Cause: the account needs the user to sign in. The reason `cancelled` means the user closed the sign-in sheet. The reason `sign-in-unavailable` comes from the host, so your plugin cannot change it. This is not a fault.

Fix: ask the user to sign in again. Check that the plugin declares the `account` capability, which `host.auth.openSignIn` needs.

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
