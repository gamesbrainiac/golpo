---
title: Glossary
targets: "1.4"
---

# Glossary

This page defines the terms that the plugin docs use. Each term has one meaning. The first section lists the terms of art. The second section lists the other terms.

## Terms of art

### Plugin

A package that the app installs. A plugin has a manifest, a bundle, an optional icon and an optional signature. The app runs the plugin code in the sandbox.

### Capability

A named ability that a plugin declares in its manifest. The capabilities of host API 1.4 are `search`, `source`, `account`, `metadata`, `progress-sync` and `texts`. The host calls only the entry points of the capabilities that you declare.

### Manifest

The file `manifest.json`, one JSON object. It declares the plugin's id, name, version, author, host API version, capabilities, permissions, bundle and icon. `golpo-plugin validate` checks it.

### Descriptor

An object that a plugin returns to tell the host where a file is and how to get it. A download descriptor comes from `getDownload`. A text descriptor comes from `getTextDownload`. The host checks a descriptor before any transfer starts.

### Host API

The set of members that the host gives a plugin, and the entry points that the host calls. This documentation targets host API 1.4. A plugin declares the version it uses in `apiVersion`.

**Host object.** The object named `host` that a plugin uses to reach the network, storage, settings, the log and the sign-in sheet. Each member needs a grant from the manifest. A member that is not granted does not exist.

### Sandbox

The engine that runs plugin code, with limits on CPU time, memory and the size of values. A plugin reaches the outside world only through the host object. The limits are listed in the limits reference.

### Trust level

How the app classifies an installed package, based on its signature. Golpo has two trust levels: `first-party` and `unverified`. Only a package that a first-party key signed is `first-party`. Every other package is `unverified`: Golpo cannot confirm who made it.

### Entry point

An exported async function that the host calls. Each capability requires its own entry points. For example, `search` and `getDetails` belong to the `search` capability.

### Credit

The unit that a title can cost. A title that costs credits has a whole number of them, from 1 to 1000. Golpo does not support a price in money. The `acquire` entry point obtains a title for the cost that the user confirmed.

### Content key

The key and the initialisation values that decrypt a downloaded file. A content key has a scheme, such as `aes-256-ctr`, and base64 values of the length that the scheme needs. The host registers the values as secrets.

## Other terms

**Edition.** One of the two builds of the app. Both install any plugin from a link, a repository address or a file, with the same consent screen and warnings. The store edition starts without plugins and offers LibriVox and Open Library in Settings. The open edition, Golpo Open, has these two installed and also offers Audnexus. Each edition has its own [callback address](account.md#the-callback-address).

**Bundle.** The JavaScript file that holds the plugin code. The manifest names it in `bundle.file`, and `bundle.sha256` holds its hash. `golpo-plugin build` writes it.

**Package.** The form in which a plugin is installed. A packed package is a `.golpo` archive. An unpacked package is the same files, kept in a folder that a web server or a repository serves.

**Icon.** An optional `.png` or `.svg` file that the manifest names. `icon.sha256` holds its hash.

**Signature.** The `signature` file beside the manifest. `golpo-plugin sign` makes it from the manifest, and it names the key that signed the plugin.

**Key id.** The id of a signing key. It is `ed25519:` followed by the public key in base64url.

**Permission.** An entry in the manifest's `permissions` that grants a member of the host object. Examples are `permissions.network`, `permissions.secureStorage` and `permissions.signIn`.

**Allowlist.** The list of host names in `permissions.network`. The host refuses a request to any other host. The entry `"*"` allows every public host. The user can also allow every public host for one plugin. See [When the user allows any website](security.md#when-the-user-allows-any-website).

**Public suffix.** A domain such as `co.uk` that many owners share. A manifest cannot declare a public suffix as a network host.

**Sign-in sheet.** The page that `host.auth.openSignIn` shows, so that the user can sign in. It needs the `account` capability.

**Secure storage.** The device's secure store, which `host.secureStorage` uses for secrets. It needs `permissions.secureStorage`.

**Confirmation token.** The token in the third argument of `acquire`. It records one user confirmation for one title and one cost. It is valid once and for 60 seconds. Use it as the store's idempotency key.

**Idempotency key.** A value that makes a repeated request count only once at the store. The confirmation token serves as this key.

**Run-time code.** The `code` of a `host.PluginError`. The five codes are `auth-required`, `not-entitled`, `rate-limited`, `network` and `plugin-fault`.

**Validation code.** A code that `golpo-plugin validate`, `pack` and `verify` print, and that the app's installer uses. The codes start with `manifest.` or `package.`.

**Reason.** The part of a `PluginError` that tells apart the causes of one code. A plugin may set some reasons. The host sets the others.

**Fault.** A call that fails with `plugin-fault`. Five faults within 10 minutes suspend the plugin.

**Retry hint.** The `retryAfterSeconds` value of a `rate-limited` error. It tells the host how long to wait before it calls the same entry point again.

**Harness.** The part of the SDK that runs a plugin in the app's engine, with the app's limits and a mock host. `golpo-plugin test --conformance` uses it.

**Conformance suite.** The checks that `golpo-plugin test --conformance` runs. The suite checks that each entry point of a declared capability behaves the way the app requires.

**Fixture.** A recorded answer to a `host.fetch` request. The conformance suite never uses the network, so each request needs a fixture.

**Troubleshooting entry.** A section of the troubleshooting guide that gives the cause and the fix of one error code.

## Related pages

- The [error code reference](../reference/errors.md) lists each run-time and validation code.
- The [host API reference](../reference/host-api.md) lists each member of the host object.
- The [entry point reference](../reference/entry-points.md) lists each entry point and its data shapes.
- The [limits reference](../reference/limits.md) lists the limits, the permission rules and the trust levels.
- The [troubleshooting guide](troubleshooting.md) explains how to debug a plugin and lists each error code.
