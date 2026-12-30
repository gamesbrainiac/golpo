# Golpo plugin trust, signing and store policy

This page is for the owner. It says who holds the key that makes a plugin
"Golpo" (first-party), how first-party plugins are signed, how the key is
replaced, how a bad plugin or key is switched off, and what to check before a
store submission.

It was written from the code on `main`, from `openspec/config.yaml` (the
owner's recorded decisions) and from design decisions D9 and D11 of
`openspec/changes/add-plugin-runtime/design.md`. Where a statement comes from
a decision, the decision is named. The store rules are quoted from Apple's and
Google's own pages, with the date they were read (section 8).

A script, `tool/check_trust_doc.dart` in this package, checks that this page
names every file in `assets/trust/` and every D11 policy point. Run it from
`packages/golpo_plugin_host` with `fvm dart run tool/check_trust_doc.dart`.

Status marker used below: **Not done yet** means a step the owner has to do and
nobody has done. No agent does these steps.

## 1. The files the app ships for trust

Both files sit in `packages/golpo_plugin_host/assets/trust/`.

- `assets/trust/first_party_keys.json` holds the public key (or keys) the app
  trusts as "Golpo". A plugin signed by one of these keys is `first-party`;
  every other plugin is `unverified` (design D9). The file holds 1 to 4 keys
  (`maxFirstPartyKeys` in `lib/src/policy.dart`). More than one key exists only
  so that one app release can carry the old and the new key together.
- `assets/trust/revoked.json` is the revocation list: a list of package hashes,
  key ids and plugin ids that must be switched off, signed by a first-party key
  (section 6).

Today both files are signed with, and `first_party_keys.json` holds, the
**TEST ONLY placeholder key**. Its private half is public in the repository
(`packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`), so anyone
can sign a package that it verifies. It exists so that development, tests and
the bundled plugins work on a debug build. See section 3.

## 2. Who holds the first-party key

The first-party plugin key is the owner's alone (design D9: "the owner holds
the first-party plugin key offline").

- No agent creates, reads, looks for or uses it. Agents use only the TEST ONLY
  development key.
- No production key exists in the repository and none may be committed. Not
  in a file, not in an example, not in a log, not in a CI configuration file.
- The private key is with the owner only: the copy the owner signs with and an
  offline backup. No hosted service holds it (section 4).

## 3. Release builds refuse the placeholder key

`FirstPartyKeys.parse` and `FirstPartyKeys.of` (in
`lib/src/trust/first_party_keys.dart`) throw `PlaceholderFirstPartyKeyError`
in a release build (one where `dart.vm.product` is set, which every Flutter
release build does) when any listed key is one of the TEST ONLY keys named in
`testOnlyKeyIds`. A release build that loads the trust store therefore fails
loudly instead of trusting a key whose private half is public.

**Never weaken this guard.** Do not remove the check, empty `testOnlyKeyIds`,
or make the check depend on a flag, an environment variable or a build
flavour. If a release build "needs" the placeholder to work, the right fix is
the production key (section 7), not a change to the guard.

**Development builds.** The owner signs only before a release (decision of
2026-12-27), so a plugin that changed since is bundled with the TEST ONLY
signature. `FirstPartyKeys.ofApp`, with which the app loads its keys, trusts
`developmentKeyId` beside the shipped key, but only when `isProductBuild`, a
compile-time constant, is false; no caller can turn it on in a release build.
There every key in `testOnlyKeyIds` counts as revoked
(`RevocationService.refusedKeyIds`), also for a plugin that a development build
installed before.

Consequence today: the bundled plugins in `app/assets/plugins/` are signed with
the placeholder key, and their index marks each entry `"placeholder": true`
(`tools/bundle-plugins.sh`). A release build does not even hold them: it gets
`app/release_plugins/` in their place, which is an empty list until the owner
has signed. This is why only debug and profile builds have working plugins at
the moment.

## 4. Signing (by the owner, on the owner's machine)

First-party packages are signed only by the owner, on their own machine (owner
decisions of 2026-12-26; design D9; add-reference-plugins design D5). No hosted
service signs, and none stores the key.

How it works (`docs/first-party-key.md` has every command):

1. The owner runs `make sign-first-party KEY=<file>` with the encrypted key
   file and types its passphrase.
2. The target builds, packs and signs the first-party plugins, checks them
   against the public key in the app and puts them into `build/first-party/`.
   It never prints, copies or stores the key, and it commits nothing.
3. `make bundle-plugins RELEASE=1` checks them again and takes them into
   `app/release_plugins/`, the bundle of release builds, which the owner commits.

**Not done yet.** The commands exist, the key does not. An agent runs them only
with the TEST ONLY key and `DRY_RUN=1`, or with throwaway keys in a test.

Residual risk, stated plainly: whoever controls the owner's machine while the
key file is readable could copy it. Keep the file encrypted or on a medium that
is connected only for signing, and review every change to the signing script.

Releases ship SHA-256 checksums and signatures only. There is no hosted
attestation service (owner decision of 2026-12-23); release provenance is a
signed file (`provenance.json` with `provenance.json.sig`) written by the
publish run and signed with the owner-held release key
(add-open-distribution design D5). That is a different key from
the first-party plugin key.

## 5. Before the first release: what the owner must do

**Not done yet. All of these are the owner's steps.**

1. Generate the production Ed25519 key pair offline. Make an offline encrypted
   backup of the private key.
2. Decide where the key you sign with is kept (section 4). It must not be a
   hosted service or this repository.
3. Put the public key id (`ed25519:` followed by the unpadded base64url of the
   32-byte public key) into `assets/trust/first_party_keys.json`, in place of
   the placeholder.
4. Run `make sign-first-party` and `make bundle-plugins RELEASE=1` (section 4) so that `app/release_plugins/`
   holds the plugins of a finished version, signed with the production key.
5. Re-sign `assets/trust/revoked.json` with the production key (section 6). A
   list that does not verify under the shipped keys is refused at launch.
6. Commit the key, the list and the plugins together. No test changes:
   `make check` passes with either key.
7. Close `docs/first-party-key.md`, which is the open to-do for this.

## 6. Revocation-list releases

The revocation list is `assets/trust/revoked.json`. It is the only way to switch
off a plugin or key that is already out there (design D9). There is no network
fetch in v1: a new list reaches users only with an app release.

- The list holds `packages` (bundle hashes), `keys` (publisher or first-party
  key ids) and `plugins` (plugin ids, optionally limited to versions), each with
  a reason the user sees, and a `sequence` number.
- Every list the owner releases has a higher `sequence` than the last released
  one. The app refuses a lower sequence, and a reused sequence with other
  content, and keeps its last verified list.
- The list is signed with a first-party key listed in `first_party_keys.json`.
  Signing command for the owner, after editing `list` in the file itself (the
  content may change; the sequence must go up):

  ```
  tools/release/sign-first-party.sh revocations --key <encrypted key file>
  ```

  The development list is signed with
  `tools/plugin-fixtures/bin/sign_revocation_list.dart --test-first-party-key`,
  which agents may run.
- The host applies the list at launch, before any plugin runs, and keeps applied
  revocations so they hold offline.
- A list that fails verification is refused. Devices with an earlier verified
  list keep it. A fresh install with no verified list blocks every plugin (it
  fails closed).

Steps for a revocation release: write the new list with a higher `sequence`,
sign it with the offline key, commit `revoked.json`, ship it in the next app
release (store and open flavours), and check on a device that the plugin shows
as revoked with the reason.

## 7. Key rotation

Rotation replaces the first-party key, for example after a suspected leak or
on a schedule. The code allows up to 4 keys in `first_party_keys.json` so that
one app release can carry both (design D9: "compromise is handled by an app
release shipping a new key and a revocation list entry").

Steps for the owner:

1. Generate the new key pair offline and back it up. Keep it where
   the old one is kept, off every hosted service; both are needed until step 4.
2. Release an app that lists both the old and the new key in
   `first_party_keys.json`, with first-party plugins signed by the new key and
   a revocation list signed by the new key.
3. If the old key is compromised, add its key id to `keys` of the revocation
   list in the same release. A `keys` entry revokes every package the key
   signed and every list it signs, so the list that revokes the old key must be
   signed by the new key, which must already be in `first_party_keys.json`.
4. In a later release, remove the old key from `first_party_keys.json`.
5. Update the tests named in section 5, step 6.

A rotation statement (a note signed by a plugin's pinned key naming a new key)
moves a plugin's pin; it never changes a plugin's trust level. Only keys in
`first_party_keys.json` make a plugin first-party.

## 8. What store policy says, and what Golpo's position is

**What the app does.** Both editions install any plugin: from a file, a link to
a package, a link to a `manifest.json` or a GitHub repository address. The
store edition starts without plugins and offers LibriVox and Open Library in
Settings; the listener installs them there. Golpo Open has these two installed
at its first start and also offers Audnexus, which a store build does not
contain. No finished version has Project Gutenberg. The owner chose
this on 2026-12-26 and knows the risk below (`openspec/config.yaml`;
open-store-plugins designs D1 to D9).

The quotations were read on **2026-12-27** at their source:

- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/):
  the page says "Last Updated: October 16, 2026".
- [Apple Developer Program License Agreement](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/):
  the page says "including its Schedule 1 last updated October 29, 2026", and
  that the version accepted in the developer account is the binding one.
- [Google Play, Device and Network Abuse](https://support.google.com/googleplay/android-developer/answer/16559646?hl=en):
  the page shows no revision date.

Each point has a short id, which the check script requires (written as "D11
point `id`"; the points are in design D11 of add-plugin-runtime).

### Apple

- (D11 point `apple-guideline-2-5-2`) Guideline 2.5.2: apps may not "download,
  install, or execute code which introduces or changes features or
  functionality of the app". A plugin from a link is downloaded code that adds a
  catalogue. **This is the most likely reason for a refusal.**
- (D11 point `apple-guideline-4-7`) Guideline 4.7: "Apps may offer certain
  software that is not embedded in the binary, specifically HTML5 and JavaScript
  mini apps and mini games, streaming games, chatbots, and plug-ins." It goes
  on: "You are responsible for all such software offered in your app". This and
  the next point are Golpo's answer to 2.5.2.
- (D11 point `apple-interpreted-code`) License Agreement, 3.3.1(B):
  "Interpreted code may be downloaded to an Application but only so long as such
  code: (a) does not change the primary purpose of the Application by providing
  features or functionality that are inconsistent with the intended and
  advertised purpose of the Application (b) does not bypass signing, sandbox, or
  other security features of the OS; and (c) for Applications distributed on the
  App Store, does not create a store or storefront for other Applications."
- (D11 point `apple-4-7-conditions`) What 4.7 asks for, and what Golpo has:

  | Rule | Asks for | Golpo |
  | --- | --- | --- |
  | 4.7.1 | "a method for filtering objectionable material, a mechanism to report content and timely responses to concerns, and the ability to block abusive users" | No filter. Reporting: a button is planned and **not built yet** (open-store-plugins task 7.2). A plugin can be switched off for everyone by an app update (section 6) |
  | 4.7.2 | no "native platform APIs or technologies" for the software "without prior permission from Apple" | Plugins reach only the host API. Whether Apple counts that API is unknown |
  | 4.7.3 | "explicit user consent in each instance" before data or permissions are shared | The consent screen before every install, and again when an update wants more |
  | 4.7.4 | "an index of software and metadata available in your app", with universal links | None. Golpo offers two plugins, both in the app. Whether pasted links count as offered is unknown |
  | 4.7.5 | "a way for users to identify software that exceeds the app's age rating", and an age restriction | None. Golpo does not know the age rating of a plugin by someone else |

- (D11 point `apple-guideline-5-2-3`) Guideline 5.2.3: no ability to "save,
  convert, or download media from third-party sources" "without explicit
  authorization from those sources". A plugin by someone else could break this,
  and Golpo cannot check it.
- (D11 point `apple-guideline-3-1-1`) Guideline 3.1.1: apps "may not use their
  own mechanisms to unlock content or functionality, such as license keys". The
  TorBox and Premiumize keys, and the credits of a store plugin, may be read
  that way.
- (D11 point `apple-guideline-2-5-19`) Guideline 2.5.19: "Don't include any
  hidden, dormant, or undocumented features in your app". And 2.3.1(a): new
  features "must be described with specificity in the Notes for Review section
  of App Store Connect (generic descriptions will be rejected)". So the review
  notes name plugin installs first (section 12).

### Google Play

- (D11 point `play-device-network-abuse`) "an app may not download executable
  code (such as dex, JAR, .so files) from a source other than Google Play. This
  restriction does not apply to code that runs in a virtual machine or an
  interpreter where either provides indirect access to Android APIs (such as
  JavaScript in a webview or browser)." Plugins are JavaScript in the QuickJS
  interpreter with the host API, so this is likely not a problem.
- (D11 point `play-interpreted-languages`) "Apps or third-party code, like SDKs,
  with interpreted languages (JavaScript, Python, Lua, etc.) loaded at run time
  (for example, not packaged with the app) must not allow potential violations of
  Google Play policies." So Golpo stays answerable for what a plugin does.
- (D11 point `play-no-self-update`) An app from Google Play "may not modify,
  replace, or update itself using any method other than Google Play's update
  mechanism." The store edition has no update check of the app. It does check
  plugins for updates.

### Golpo's position

- (D11 point `advertised-purpose`) Plugins only implement the advertised purpose
  (finding and downloading audiobooks and their free companion ebooks) through a
  fixed host API that adds no new device capabilities.
- (D11 point `any-source-installs`) Both editions install any plugin at the
  listener's own risk. A plugin that Golpo did not sign shows "Unverified plugin
  — Golpo cannot confirm who made this", and Install stays off until the
  listener ticks "I understand the risk".
- (D11 point `offered-plugins-in-binary`) The two offered plugins are inside the
  app package and are reviewed with it. Installing them downloads no code.
- (D11 point `no-plugin-directory`) Nothing in the app lists, advertises or links
  to plugins by others.
- (D11 point `any-website`) The consent screen names the websites a plugin may
  contact, **or** says "Can contact any website" for a plugin that asks for
  `"*"`. For such a plugin there is no list. **Golpo's own LibriVox plugin asks
  for it**, because TorBox and Premiumize hand out download links on servers
  that nobody can list in advance. So never write that consent names every
  website.
- (D11 point `no-money-purchases`) Money purchases are not supported at all
  (credits only).

### What is not known

How a reviewer weighs 2.5.2 against 4.7 for an app like this; whether the host
API counts under 4.7.2; whether a pasted link counts as software "offered"; and
which age rating the stores' questions lead to. No precedent was looked for and
none is claimed. If Apple refuses, nothing is changed without the owner. Golpo
Open does not go through store review.

### Re-checking

- (D11 point `recheck-before-submission`) Rules are re-checked against the
  current guideline text before each store submission. The owner reads the
  current Apple and Google text again; this page is not a substitute.

## 9. Owner decisions that bear on review

From `openspec/config.yaml`:

- **The store edition installs any plugin** (2026-12-26), "just like the open
  version allowing you to install any plugin at your own risk, but does not come
  with plugins installed". Section 8 says what that means for review.
- **No finished version has Project Gutenberg** (2026-12-27). The plugin is an
  example in the repository and in development builds.
- **Only Golpo Open has Audnexus** (2026-12-30), on Android and iPhone. Its data
  comes from Audible's catalogue through a public service, and covers load from
  an Amazon server. `make guard-flavours` and `make build-check` fail when its
  package is in a store build.
- **A plugin may ask for any public website** (2026-12-27) with `"*"`. HTTPS on
  port 443, the refusal of local and private addresses and the named sign-in
  sites stay.
- **"Report a problem with this plugin"** (2026-12-27) will open a public GitHub
  issue form. Not built yet.
- **No real Audible integration and no DRM circumvention.** The Audible-style
  flow (account, credits, purchase, protected download with key delivery) is
  proven only against a mock store that runs in podman, by a development-only
  plugin that is not bundled in release builds. Real first-party plugins are
  DRM-free: LibriVox and Open Library. **The host API can do it all the same**: a
  plugin by someone else may sign in to a store, spend credits after the
  listener confirms, and hand Golpo the content key that the store issued, with
  which Golpo decrypts the file. The review notes say so.
- **The LibriVox debrid route (TorBox, Premiumize) stays in every build**
  (2026-12-23), store builds included. It is optional, off by default
  (`downloadRoute` is `direct`), and uses a subscription the user buys
  themselves with the provider. The user's provider key is stored in the
  platform keychain. The plugin sends it only to the provider's own API. A
  TorBox download link also contains the key, so the server that TorBox names in
  that link receives it. Golpo uploads the book's `.torrent` file from
  archive.org to the provider; the provider fetches the book, and the app itself
  does not use BitTorrent.
- **Money purchases are not supported anywhere.** The plugin API has no money
  acquisition method and no price display.

## 10. Pre-submission checklist (App Store and Google Play)

Tick each item for the exact build being submitted.

- [ ] Re-read the current Apple and Google texts named in section 8, and correct
      each quotation and date there (D11 point `recheck-before-submission`).
- [ ] The build is the store edition: About says "Store edition", and
      `make guard-flavours` passes. The guard proves that the build has the
      install routes together with the unverified warning and the risk tick, and
      nothing of Golpo Open's own update check. Not done yet in the repository:
      no command makes a store build that is signed for a store.
- [ ] A fresh install starts without plugins and offers exactly LibriVox and Open
      Library (`offered-plugins-in-binary`). The packages of Project Gutenberg
      and Audnexus are not in the build and the app does not list them. Their ids
      stay in the app's code, which holds the rules about them, and their file
      names in Flutter's asset manifest (`AssetManifest.bin`).
- [ ] An unsigned plugin installs from a file and from a link, and only after the
      warning and the tick (`any-source-installs`).
- [ ] The app lists and links to no plugin by anyone else (`no-plugin-directory`).
- [ ] `assets/trust/first_party_keys.json` holds only the production key. None of
      the key ids in `testOnlyKeyIds` is in it, and the release build starts
      without `PlaceholderFirstPartyKeyError` (section 3).
- [ ] The bundled plugins in the build are signed by the production key and
      carry no `"placeholder": true` flag (section 5).
- [ ] `assets/trust/revoked.json` is signed by the production key and has the
      highest `sequence` released so far (section 6).
- [ ] The mock-store plugin is not in the build (section 9).
- [ ] The build was made without `GOLPO_DEV_HOSTS` and its artefact does not
      contain the development marker (section 11).
- [ ] No money purchase, price display or external payment link exists in the
      app or in the two offered plugins (`no-money-purchases`).
- [ ] The review notes are those of section 12, finished: every sentence was
      checked against this build, every `[bracket]` is filled in, and a test
      plugin for the reviewer is at the address they give.
- [ ] Release checksums, signatures and the signed provenance file exist for the
      build (section 4).

## 11. Development hosts (`GOLPO_DEV_HOSTS`)

Development builds reach the local mock store (`mock-store.golpo.test`) through
the same secure HTTP client that serves `host.fetch`. That client normally
refuses private addresses and trusts only the platform's certificate roots. The
compile-time define `GOLPO_DEV_HOSTS` (design D9 of
`openspec/changes/add-reference-plugins/design.md`) relaxes exactly two rules,
and only for a fixed list of names:

- **Names**: `mock-store.golpo.test`; with `GOLPO_DEV_FIXTURES=true` also
  `librivox.org`, `archive.org` and `dn720001.ca.archive.org`. The list is in
  `lib/src/services/dev_hosts.dart`. No plugin, manifest, setting or server
  answer can add a name. A listed name must still be on the plugin's own
  network allowlist.
- **Trust**: a listed name is checked against the development CA only (the
  public `tools/mock-store/pki/ca.pem` that `gen.sh` makes on each machine,
  passed as `GOLPO_DEV_CA_PEM`). No other host ever trusts that CA. The CA's
  private key is never bundled or referenced.
- **Address**: a listed name may resolve to one non-public address, the one
  given as `GOLPO_DEV_HOST_ADDRESS` (`10.0.2.2` on the emulator, `127.0.0.1` on
  the simulator, the Mac's Wi-Fi address for a tablet). It must be a loopback
  or private address. Any other private address is refused, as before.

Everything else stays as it is: HTTPS only, port 443 only, the redirect checks
at every hop, the header rules and the limits.

**No store, release or open release target ever sets `GOLPO_DEV_HOSTS`.** It is
`false` by default. Without it the development code cannot be reached and the
compiler removes it, so the build holds no development CA, no name list and no
exemption. The define is set for test runs (`tools/test.sh` and one step file of
the tooling suite) and by one build script, `tools/android/build-dev.sh`. Two
debug builds get it from there: `make build-android-dev`, and the test copy of
`make e2e-android TARGET=emulator`. `test/dev/dev_build_users_test.dart` keeps
the list of every file in the repository, documents aside, that names the
defines, that script or its target, with a reason for each, and fails when
another file does or when a listed build file does so once more. It finds
mistakes; it cannot find a name that somebody hides on purpose. That is what the
scan of the finished files is for. The development code contains the marker
string `golpo-dev-hosts-enabled-d9-4f2c81` (`devHostsMarker`). The release
guardrail checks that a release artefact does not contain it.

The release guardrail is `tools/guardrails/no-dev-trust.sh` (task 4.15).
`make guard-dev-trust` builds the release APK of both flavours and fails if
either contains the marker, a development host name, the channel keys of the
development path, the development CA (its subject name; with
`tools/mock-store/pki/ca.pem` at hand also its DER bytes, base64 body and
SHA-256 fingerprint), a debug network security configuration (`debug-overrides`,
`golpo_dev_ca`, cleartext, any `networkSecurityConfig` in the manifest) or a
debug kernel. `tools/guardrails/no-dev-trust.sh ARTEFACT...` scans other
artefacts, such as an IPA or a `.app` (it also flags App Transport Security
relaxations in an `Info.plist`). The same scan runs by itself on each file that
`make release-prepare` builds, and a finding ends the release: the store AAB and
the store archive (`tools/release/build-store.sh`), the open APKs and the open
IPA. It does not see what the owner exports from the archive in Xcode, or what a
store makes of the AAB. Its fixture test, run by `make check`, plants
each marker and checks that the guardrail fails and names the file.

## 12. Draft review notes

Drafts for the owner, written on 2026-12-27. **Not ready to send**: the
`[brackets]` are open, and task 8.2 of open-store-plugins checks each sentence
against the build. Leave a sentence out when it is not true of that build. Never
shorten the part on plugins by strangers.

The app is shown in the notes as it is on `main`. The report button is not in it
yet; when it is, add: "Every plugin's page has 'Report a problem with this
plugin', which opens our public issue form on GitHub."

App Store Connect takes at most 4000 bytes of notes
([its help page](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/),
read on 2026-12-27). Count them again after filling in the brackets.

### App Store Connect, Notes for Review

```text
WHAT GOLPO IS
Golpo is an audiobook player. It plays audiobooks that the user imports, and it
finds and downloads audiobooks through plugins.

PLUGINS: THE APP INSTALLS CODE THAT IS NOT IN THE BINARY
Please read this part first. Users can add plugins to Golpo, including plugins
that we did not write and have not checked.
- A plugin is JavaScript. It can add a catalogue to search, a source of
  downloads, book details, or texts to read along.
- The app starts with no plugin installed. Two plugins of our own, LibriVox and
  Open Library, are inside the app binary. The user can install them in
  Settings > Plugins.
- In Settings > Plugins > Add plugin the user can also install any other plugin:
  from a file, from a link, or from a GitHub repository address. This code is
  downloaded and is not part of the binary you review.
- Golpo has no list or directory of plugins by others and does not link to any.
  The user must bring the file or the address.
- We do not review, filter or age-rate plugins by others.

WHAT THE USER SEES BEFORE AN INSTALL
- Every install shows a screen with what the plugin can do and which websites it
  can contact. A plugin may ask for any website; the screen then says "Can
  contact any website". Our own LibriVox plugin asks for this, because the
  download services described below use servers we cannot list in advance.
- A plugin that we did not sign is marked "Unverified plugin - Golpo cannot
  confirm who made this". The Install button works only after the user ticks
  "I understand the risk".
- Golpo checks plugins from a link or repository for updates and installs one
  only when the user taps Update. Our own two are updated with the app. A plugin
  that wants more access asks the user again.

WHAT A PLUGIN CAN AND CANNOT DO
- Plugins run in a JavaScript interpreter (QuickJS) inside the app. They get a
  fixed set of functions: web requests over HTTPS, their own small storage and
  settings, a log, and sign-in.
- They have no access to the user's files or to other plugins' data.
- A plugin can sign the user in to a store, after a warning if it is unverified.
- A plugin can use credits that the user has at such a store to get a book. Golpo
  asks for confirmation first, but cannot see what a plugin does in the store.
  Golpo has no payment in money.
- A plugin can give Golpo a decryption key that a store issued for a protected
  file, and Golpo decrypts the file. Our own two plugins do none of these three.
- The user can turn off or remove a plugin. We can block a harmful plugin for all
  users with an app update.

THE TWO PLUGINS IN THE BINARY
- LibriVox: free public-domain audiobooks from librivox.org and archive.org.
- Open Library: book descriptions and covers from openlibrary.org. It sends the
  title and author of imported books there.
- Optional, off by default: LibriVox can download the same books through TorBox or
  Premiumize, paid services by other companies. The user types in the key of
  their own account. The app sends the service the book's torrent file from
  archive.org, the service fetches the book, and the app downloads it over HTTPS.
  The app itself does not use BitTorrent.

HOW TO TEST
1. Settings > Plugins: "No plugins installed". Under "Plugins from Golpo", tap
   Install at LibriVox and accept.
2. Search for "[title]", open the book and download it.
3. Settings > Plugins > Add plugin: paste [address of the test plugin] and tap
   "Install from link". This plugin is not signed by us, so you see the warning
   and the tick box.
No Golpo account exists or is needed.

GUIDELINES
We believe plugins fall under guideline 4.7 (plug-ins) and section 3.3.1(B) of
the License Agreement (interpreted code). We know that 2.5.2 limits downloaded
code.
```

### Google Play Console, notes for the review

```text
Golpo is an audiobook player. Users can add plugins to it, including plugins that
we did not write and have not checked.

- A plugin is JavaScript that runs in an interpreter (QuickJS) inside the app. It
  has no direct access to Android APIs, only to a fixed set of functions: web
  requests over HTTPS, its own small storage and settings, a log, and sign-in.
  The app downloads no dex, JAR or .so files.
- The app starts with no plugin installed. Two plugins of our own, LibriVox and
  Open Library, are inside the app package. The user can install them in
  Settings > Plugins.
- In Settings > Plugins > Add plugin the user can install any other plugin from a
  file, a link or a GitHub repository address. This code does not come from
  Google Play. Golpo has no list of plugins by others and does not link to any.
  We do not review, filter or age-rate them.
- Every install shows what the plugin can do and which websites it can contact.
  A plugin may ask for any website; the screen then says "Can contact any
  website". Our own LibriVox plugin asks for this. A plugin that we did not sign
  shows a warning, and the user must tick "I understand the risk".
- A plugin can sign the user in to a store, use credits the user already has
  there, and give Golpo a decryption key that the store issued for a protected
  file. Golpo asks for confirmation before credits are used, but cannot see what
  a plugin does in the store. Our own two plugins do none of this. Golpo has no
  payment in money.
- Optional, off by default: the LibriVox plugin can download the same
  public-domain books through TorBox or Premiumize, paid services by other
  companies, with the user's own account key. The app sends the service the
  book's torrent file; the app itself does not use BitTorrent.
- Golpo looks for updates of plugins that came from a link and installs one only
  when the user taps Update. The app itself is updated only by Google Play.
- We can block a harmful plugin for all users with an app update.

To test: Settings > Plugins, install LibriVox, search for "[title]" and download
it. Then Add plugin, paste [address of the test plugin], tap "Install from link"
and read the warning. No Golpo account exists or is needed.
```
