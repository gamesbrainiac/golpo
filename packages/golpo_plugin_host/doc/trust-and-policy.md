# Golpo plugin trust, signing and store policy

This page is for the owner. It says who holds the key that makes a plugin
"Golpo" (first-party), how first-party plugins are signed, how the key is
replaced, how a bad plugin or key is switched off, and what to check before a
store submission.

It was written from the code on `main`, from `openspec/config.yaml` (the
owner's recorded decisions) and from design decisions D9 and D11 of
`openspec/changes/add-plugin-runtime/design.md`. Where a statement comes from
a decision, the decision is named. Nothing here is new store guidance: the
store rules are quoted from D11 and nothing else.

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
(`tools/bundle-plugins.sh`). A product build never lists them. This is why only
debug builds have working plugins at the moment.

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
   `app/assets/plugins/`, which the owner commits.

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
4. Run `make sign-first-party` and `make bundle-plugins RELEASE=1` (section 4) so that the bundled plugins in `app/assets/plugins/`
   are re-signed with the production key (the entries then lose the
   `"placeholder": true` flag).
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

All points here are from design D11 of add-plugin-runtime. This page does not
add review guidance of its own. Each point has a short id, which the check
script requires (the id is written as "D11 point `id`").

### Apple

- (D11 point `apple-interpreted-code`) The Developer Program License Agreement
  permits downloaded interpreted code only if it does not change the app's
  primary purpose, does not create a store or storefront for other code, and
  does not bypass OS signing or sandboxing.
- (D11 point `apple-guideline-2-5-2`) App Review Guideline 2.5.2 forbids
  downloading code that changes features.
- (D11 point `apple-guideline-4-7`) Guideline 4.7 sets conditions for plug-in
  style software not embedded in the binary.
- (D11 point `advertised-purpose`) Golpo's position: plugins only implement the
  advertised purpose (finding and downloading audiobooks and their free
  companion ebooks) through a fixed host API that adds no new device
  capabilities.
- (D11 point `safe-mode-bundled-only`) In safe mode the only plugins are the
  bundled first-party ones, reviewed as part of the binary, with no in-app
  sideloading and no plugin directory.
- (D11 point `no-money-purchases`) Money purchases are not supported at all
  (credits only), which keeps the plugin API clear of Guideline 3.1 in-app
  purchase rules.

### Google Play

- (D11 point `play-device-network-abuse`) The Device and Network Abuse policy
  forbids downloading executable code from outside Play but explicitly allows
  code running in a virtual machine or interpreter with only indirect access to
  Android APIs; QuickJS with the host API qualifies.
- (D11 point `play-safe-mode`) Play builds still use safe mode to keep review
  predictable.

### Re-checking

- (D11 point `recheck-before-submission`) Rules are re-checked against the
  current guideline text before each store submission. The owner reads the
  current Apple and Google text again; this page is not a substitute.

## 9. Owner decisions that bear on review

From `openspec/config.yaml`:

- **No real Audible integration and no DRM circumvention.** The Audible-style
  flow (account, credits, purchase, protected download with key delivery) is
  proven only against a mock store that runs in podman, by a development-only
  plugin that is not bundled in release builds. Real first-party plugins are
  DRM-free: LibriVox and Open Library.
- **The LibriVox debrid route (TorBox, Premiumize) stays in every build.** It is
  optional, off by default (`downloadRoute` is `direct`), and uses
  subscriptions the user buys themselves with the provider. The user's provider
  key is stored in the platform keychain and sent to no host other than the
  provider's own API and download hosts.
- **Money purchases are not supported anywhere.** The plugin API has no money
  acquisition method and no price display.

The owner has decided the debrid route (2026-12-23): it stays in every build,
store builds included, because it is completely optional and the user buys the
subscription themselves. D11 says nothing about it. Describe it plainly in the
review notes.

## 10. Pre-submission checklist (App Store and Google Play)

Tick each item for the exact build being submitted.

- [ ] Re-read the current Apple and Google guideline text named in section 8
      (D11 point `recheck-before-submission`).
- [ ] The build is the store flavour with `GOLPO_STORE_SAFE` on (design D10), so
      only the bundled plugins exist and the sideload code is compiled out
      (`safe-mode-bundled-only`, `play-safe-mode`). Not done yet in the
      repository: there are no `build-<platform>-store` targets in the
      `Makefile`; add-open-distribution adds them.
- [ ] The app shows no way to install, browse or find plugins from outside the
      binary (`safe-mode-bundled-only`).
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
- [ ] No money purchase, price display or external payment link exists
      (`no-money-purchases`).
- [ ] The review notes describe plugins as implementing only the advertised
      purpose through the fixed host API (`advertised-purpose`) and say that
      the plugins are bundled and reviewed with the binary.
- [ ] The review notes describe the debrid route plainly: optional, off by
      default, and using a subscription the user buys from the provider outside
      the app (section 9).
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
exemption. The only place in the repository that sets the define is the test
run in `tools/test.sh`, and `test/dev/dev_hosts_test.dart` fails if any build
target, script or CI job starts setting it. The development code contains the
marker string `golpo-dev-hosts-enabled-d9-4f2c81` (`devHostsMarker`). The release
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
relaxations in an `Info.plist`). Its fixture test, run by `make check`, plants
each marker and checks that the guardrail fails and names the file.

