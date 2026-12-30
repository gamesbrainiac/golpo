---
title: Publishing a plugin
targets: "1.4"
---

# Publishing a plugin

This guide takes a finished [plugin](glossary.md#plugin) to your listeners. It covers the package, the signing key, versions, API version compatibility, updates and where to host the package. It ends with a review checklist you can run before each release.

There is no plugin registry. You publish from your own repository or web address, and listeners paste that address into Golpo. Every command here is `golpo-plugin`, the CLI of the plugin SDK. The CLI is not on your `PATH` until the SDK is installed. In a project that has the SDK installed, write `npx golpo-plugin`, or use the `scripts` that `golpo-plugin init` wrote into `package.json`.

## The package

A package is a `.golpo` archive. It holds `manifest.json`, the bundle, the icon when you have one, and `signature` when you signed it. It holds nothing else. `golpo-plugin pack` refuses an archive that the app would refuse, and it writes nothing when a check fails. See [limits](../reference/limits.md) for the size limits of a package.

Build the bundle first. Then pack:

```sh run
golpo-plugin validate
golpo-plugin build
golpo-plugin pack
```

`validate` applies the app's [manifest](glossary.md#manifest) rules and exits 0 when the manifest is valid. `build` writes the bundle and its `bundle.sha256` into the manifest. `pack` writes `<id>-<version>.golpo` in the plugin folder. Use `--out <file>` to choose another name.

A package without a signature still packs. The command prints a warning that the app installs it as unverified. Pass `--allow-unsigned` when that is what you want.

Check a package the way the app does:

```sh run
golpo-plugin verify org.example.books-0.1.0.golpo
```

`verify` exits 0 when the app would accept the package and it is signed. It exits 1 for an unsigned package unless you add `--allow-unsigned`. The codes it prints are listed in the [error reference](../reference/errors.md).

## Signing keys

Sign what you publish with your own publisher key. The Golpo repository holds some TEST ONLY keys for its own tests. Their private halves are public, so a signature made with one proves nothing. Never sign your plugin with a key you found there.

You sign with an Ed25519 key. Create one once for each plugin author, not for each plugin:

```sh run
golpo-plugin keygen --out publisher.key
```

`keygen` writes the private key to `publisher.key`, readable only by you, and the key id to `publisher.key.pub`. The key id looks like `ed25519:` followed by the public key. `keygen` never overwrites a file.

Keep the private key safe:

- Keep it out of version control. The `.gitignore` that `init` wrote ignores `*.key`.
- Back it up somewhere private. If you lose it, you cannot sign an update that the app accepts (see [updating a plugin](#updating-a-plugin)).
- In CI, store the contents of the key file in a secret named `GOLPO_PLUGIN_KEY`. No command takes key material as an option, so a key never lands in shell history or a process list.
- On macOS and Linux, a key file that other users can read is refused.

Sign the unpacked plugin folder, or sign a package:

```sh run
golpo-plugin sign --key publisher.key
golpo-plugin pack --sign --key publisher.key
```

`sign` adds `keyId` to `manifest.json` when it has none, and writes `signature` beside it. `pack --sign` does both steps and packs. A signature covers the manifest, and the manifest holds the bundle hash. After you change any file, build, then sign again. A package whose signature does not verify is never packed, and `pack` names `package.bad-signature`.

### What a signature gives you

A signature tells the app who published each update. It does not make your plugin first-party. Golpo gives the first-party [trust level](glossary.md#trust-level) only to keys in its own keyring. A plugin you sign with your own key is unverified, and so is an unsigned plugin. See [limits, permissions and trust levels](../reference/limits.md) for what the user sees at install and at sign-in for each trust level.

Your key still matters. The app pins the key of the first version that a user installs. Later updates must carry the same key. An unsigned package never replaces a signed plugin.

## Versions

The `version` in `manifest.json` is a semantic version, such as `1.4.2`. `golpo-plugin validate` rejects anything else with `manifest.invalid-field` on `version`. The `version` in `package.json` is separate and the app ignores it.

The app compares versions by semantic version precedence when it updates:

- A version must be strictly higher than the installed one. A lower version is refused as a downgrade.
- The same version is refused, even when the content changed. Give every changed package a new version.
- Build metadata after `+` does not count: `1.2.0+2` does not update `1.2.0+1`.
- A pre-release such as `1.3.0-beta.1` ranks below `1.3.0`.

Raise the major number when you remove a [capability](glossary.md#capability) or change what the plugin does in a way that listeners will notice. Raise the minor number for a new feature. Raise the patch number for a fix.

## API version compatibility

This section says which versions of the app run your plugin, and how that can change.

### What the app supports today

The app supports [host API](glossary.md#host-api) 1.0, 1.1, 1.2, 1.3 and 1.4. This SDK targets 1.4. `apiVersion` in `manifest.json` names the version that your plugin needs, as `major.minor`. The app runs a plugin when both of these are true:

- Its major number equals the app's major number.
- Its minor number is not higher than the app's minor number.

The plugin gets the version it declares. A plugin that declares `1.0` still reads `1.0` in `host.apiVersion` on an app that supports 1.4. Declare the lowest version that has everything you use. Then more versions of the app can run your plugin.

### What a new minor version changes

A new minor version only adds optional things. It does not remove or change what is there. A plugin that declares an earlier minor does not see the additions.

- API 1.1 added the `secret` setting type and `host.settings.secret`.
- API 1.2 added the `preparing` detail of a `rate-limited` answer from `getDownload`.
- API 1.3 added the entry `"*"` of `permissions.network`, which allows any public website. See [Contact any website](security.md#contact-any-website). It needs SDK version 0.2.0 or later. Version 0.1.0 targets 1.2.
- API 1.4 added the optional `tags` of an item. See [Tags on an item](search.md#tags-on-an-item). SDK version 0.3.0 targets it.

Two rules became stricter for every plugin, whatever version it declares. Both are security fixes.

- `host.auth.openSignIn` is refused while `acquire` runs. See [An expired session during a purchase](account.md#an-expired-session-during-a-purchase).
- On a redirect to another host, `host.fetch` used to drop only `Authorization`, `Proxy-Authorization` and `Cookie`. It now sends only a short list of headers and never the request body. See [what a redirect carries](security.md#contact-any-website).

You learn about a new minor from a new SDK release. The release has the types of that minor, and its documentation names the version at the top of each page. The reference marks each addition with "Since API", such as "Since API 1.2". The version of the SDK package is a separate number and does not name a host API version.

### What a new major version means

Removing something, or changing what it means, needs a new major version. The app supports one major version at a time. When the app moves to a new major, it stops running plugins that declare the old one. You then port the plugin and publish an update.

### What happens to an incompatible plugin

- A newer API than the app supports is refused at install with `package.api-too-new`. The user sees "This plugin needs a newer version of Golpo. Update the app to use it."
- A major number below the app's is refused at install with `package.api-unsupported`.
- An installed plugin that an app update no longer supports stays installed, disabled, with the status "Needs update". Its data is kept until the user updates or removes it.

Both codes are in the [error reference](../reference/errors.md).

### What unverified means for your plugin

Every plugin that Golpo did not sign is `unverified`, whether you sign it or not. It means that Golpo cannot confirm who made the plugin. It says nothing about the quality of your code. You cannot get the first-party [trust level](glossary.md#trust-level) for your plugin.

Listeners can install an unverified plugin in both editions of the app. Both show the same things:

- The badge "Unverified" wherever the app names your plugin.
- A warning at install: "Unverified plugin — Golpo cannot confirm who made this". The user must tick "I understand the risk" before Install works.
- A warning before every sign-in, when your plugin has the `account` [capability](glossary.md#capability).

The [sandbox](glossary.md#sandbox), the limits and the permissions are the same as for a first-party plugin. [Limits, permissions and trust levels](../reference/limits.md#trust-levels) has the full wording.

### Check the version before a release

`golpo-plugin validate` prints a warning, and still exits 0, when `apiVersion` is a newer minor than the SDK targets: "types for API version 1.9 are unavailable". `pack` and `verify` do not check `apiVersion` against the host.

The conformance suite does. `golpo-plugin test --conformance` stops with exit code 2 when the plugin declares a newer API. The message is "plugin declares API 2.0, which is newer; host supports API 1.4". Run it before every release.

The [entry points](glossary.md#entry-point) and host members are in the [host API reference](../reference/host-api.md) and the [entry point reference](../reference/entry-points.md).

## Updating a plugin

An update is a package with the same `id` and a higher `version`, signed by the same key. The app treats every install of an `id` that is already installed as an update, whatever the source. It never treats it as a new install that inherits data.

The app refuses an update in these cases and keeps the installed version running:

- The package is signed by a different key, with no valid rotation. The user sees "This update is from a different publisher".
- The package is unsigned and the installed plugin is signed. The user sees "This update is not signed by the plugin's publisher" for an update found by a check. The user sees "This plugin is already installed from a different publisher" for a package opened by hand.
- The version is not higher, as described in [versions](#versions).

The SDK has no command that makes a key rotation statement. Treat a lost or replaced key as a break: listeners must remove the plugin and install the new one, which wipes its data. Plan your key custody to avoid it.

An update of an unsigned plugin cannot confirm that the author is the same. The app shows the full consent screen again, with the warning "Golpo cannot confirm this update is from the same author".

### Permission changes and consent

Before an update applies, the app compares the new manifest with the installed one. If the update adds anything below, the user is asked to consent again before the update applies:

- a capability,
- a network domain, including a wildcard that reaches hosts the old list did not,
- `"*"`, which allows any public website,
- a sign-in domain,
- secure storage.

The user sees a screen that shows only the added and removed permissions, such as "New: can contact analytics.example.com". The old version keeps running until the user approves. If the user declines, nothing changes.

Adding the domain `cdn.example.org` to `permissions.network` is the usual case. The change to the manifest looks like this:

```json
{
  "permissions": {
    "network": ["books.example.org", "cdn.example.org"]
  }
}
```

The app asks for consent again for that update. It also asks when the trust level drops from first-party to unverified. Removals alone never need consent. A change of `apiVersion`, of settings or of the description does not need it either.

An update that adds no permission applies after a single tap on Update. Data is kept by every applied update: storage, secure storage, cookies, settings, logs and the sign-in state. Only removing the plugin wipes it.

Ask for fewer permissions than you think you need. Every added permission is a prompt that some listeners will decline.

## Distributing without a registry

You choose where the package lives. In every case the app checks the package itself: the hash, the signature and the manifest rules. Trust never comes from the address.

Both editions of the app install plugins, in the same way. Settings, then Plugins, then Add plugin offers "Install from link" and "Choose a package file". The link can be a package, a `manifest.json` or a repository address. Test the flows below in either edition.

**QR codes do not work yet.** The app has no scanner, so it shows no control for one. Give your listeners a link.

**There is no public release of the app yet.** To install a plugin today, someone must build the app from the [Golpo repository](https://github.com/gamesbrainiac/golpo). [Getting started](getting-started.md#10-install-it-in-the-app) shows how on Android.

### From a GitHub repository

Attach the signed `.golpo` package to a release of your repository. The release must not be marked as a pre-release.

1. Raise `version` in `manifest.json`, then build, sign and pack.
2. Run `golpo-plugin verify` on the package.
3. Create a release for the new version and attach the `.golpo` file to it.

Listeners paste the repository address, `https://github.com/<owner>/<repo>`, into Add plugin. The app finds the latest release that is not a pre-release and downloads its `.golpo` asset. If the release has several `.golpo` assets, the app lists them by file name and the user picks one. A release with no `.golpo` asset gives the message "No Golpo plugin was found in this repository's latest release".

The app remembers the address as the plugin's source. It tells the user at install that it will contact that address to look for updates. Listeners receive later releases as updates: the app checks the address at most once a day, and when the user chooses Check for updates. The screens show "Update available". An update never installs without a tap, and it follows the rules in [updating a plugin](#updating-a-plugin).

### From a link

You can host the `.golpo` file at any HTTPS address. Listeners paste that address. The app follows up to 5 redirects, requires HTTPS at every step and refuses private and loopback addresses. A link to a package that moves is fine, as long as every hop uses HTTPS.

A plugin that a user opened from a file has no update source. Updates must be installed by hand.

### Which edition your listeners need

Either one. Both editions install your plugin from a repository address, a link or a file. The consent screen, the warning for an unverified plugin and the update checks are the same.

The editions differ in the plugins they start with. The store edition starts without plugins and offers LibriVox and Open Library in Settings. Golpo Open has these two installed from the start. It also offers Audnexus, which the store edition does not have. Golpo lists no plugins by other authors, so listeners need your address in both.

A plugin with the `account` [capability](glossary.md#capability) has one thing more to do. Each edition has its own callback address, and the store must know both. See [the callback address](account.md#the-callback-address).

## Publishing as two plain files

You can skip the `.golpo` archive. Publish `manifest.json` and the bundle as two plain files in the same web directory, or attach both to one release. The app fetches the bundle from beside the manifest.

Both editions of the app install this form from a link to `manifest.json`. They can also install it from a file. The user picks `manifest.json` with "Choose a package file", and the app then asks for the bundle file. It takes only those two files, so this route fails for a signed plugin and for a plugin with an icon. Give those listeners a link or a `.golpo` package.

`pack --unpacked` writes the two files for you. Run `build` first. The command needs an output folder that does not exist or is empty, and its parent folder must exist. It fills in `bundle.sha256` when the manifest has none, checks the files as the app would, and writes nothing when a check fails. The folder `unpacked` receives the files:

```sh run
golpo-plugin pack --unpacked --allow-unsigned --out unpacked
```

```text output
wrote unpacked package <work>/unpacked: {{bytes}} bytes
files: manifest.json ({{bytes}} bytes), plugin.js ({{bytes}} bytes)
bundle sha256: {{hash}}
unsigned: no signature in the package
```

The manifest in that folder names the bundle and holds its hash:

```sh run
grep '"sha256"' unpacked/manifest.json
```

```text output
    "sha256": "{{hash}}"
```

The bundle name must be a plain file name that ends in `.js` and sits beside the manifest. A name such as `../plugin.js` or a full address is refused with `package.bundle-path-invalid`, or with `package.bundle-other-host` for another host. Check the folder the way the app would:

```sh run
golpo-plugin verify --allow-unsigned unpacked
```

```text output
<work>/unpacked: valid (org.example.books 0.1.0)
  unsigned: the package has no signature; accepted because of --allow-unsigned (the app installs it as unverified)
  bundle: plugin.js, {{bytes}} bytes, sha256 {{hash}}
```

Commit the two files to a directory that your host serves, or attach them to a release. Commit them when the link should stay the same. Attach them to a release when each version needs its own link.

Listeners paste the HTTPS address of `manifest.json`, such as `https://example.org/books/manifest.json`. A repository address looks for a `.golpo` asset, so it does not apply here. The same redirect and address rules as for a package link apply. The app takes the bundle from the manifest's own directory and refuses any other place.

A plugin with no signature installs as unverified, and the consent screen says so. Sign it to tell the app who published each update. `pack --unpacked --sign` also writes a `signature` file, and the app checks it when the file sits beside the manifest:

```sh run
golpo-plugin pack --unpacked --sign --key publisher.key --out signed
```

```text output
wrote unpacked package <work>/signed: {{bytes}} bytes
files: manifest.json ({{bytes}} bytes), plugin.js ({{bytes}} bytes), signature ({{bytes}} bytes)
bundle sha256: {{hash}}
signed by key id: ed25519:{{key}}
```

Publish `signature` beside the manifest too. A signature that does not verify fails the install. Your own key still gives the unverified [trust level](glossary.md#trust-level), as for a package.

## Review checklist

Run each proof before you publish a version. An item passes when its proof does what it says.

- The manifest follows the app's rules. Proof: `golpo-plugin validate` exits 0 and prints `valid`.
- The bundle matches the manifest. Proof: `golpo-plugin build` prints `already up to date` for the manifest, and `git status --short` shows no change to `plugin.js` or `manifest.json`.
- The plugin passes the capability checks, offline, and its `apiVersion` is one the host supports. Proof: `golpo-plugin test --conformance` ends with `Conformant:` and exits 0.
- The version is new and valid. Proof: `git tag --list v1.4.2` prints nothing, where `v1.4.2` is the new version, and `golpo-plugin validate` exits 0.
- You know every permission the update adds. Proof: `git diff v1.4.1 -- manifest.json` shows each added capability, network domain, sign-in domain and `secureStorage` change, where `v1.4.1` is the last release.
- The package is signed, and the app would accept it. Proof: `golpo-plugin verify org.example.books-1.4.2.golpo` exits 0 and prints `signed by key id:`.
- The key is the one of your earlier releases. Proof: `git show v1.4.1:manifest.json` has the same `keyId` as `grep keyId manifest.json`.
- The private key is not in the repository. Proof: `git ls-files '*.key'` prints nothing.
- The file on the release is the file you verified. Proof: `shasum -a 256 org.example.books-1.4.2.golpo` prints the same digest for your file and for the downloaded asset.
