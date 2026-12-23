# TODO (owner): the first-party plugin key is a TEST ONLY placeholder

**Status: open. No release build may ship until this is done.**

`packages/golpo_plugin_host/assets/trust/first_party_keys.json` is the public
key the app trusts as "Golpo" (first-party, design D9 of add-plugin-runtime).
It currently holds the **TEST ONLY fixture first-party key**
(`ed25519:7x9BFvdpmnyzXl-z2mS35NvLYY2j8mvVdLGpidwtB7w`), whose private seed is
public in `packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`.
Anyone can sign a package that this key verifies.

No production key exists in the repository, and none must: the owner holds
the first-party private key offline and signs first-party packages only in a
manual, owner-triggered CircleCI pipeline (`openspec/config.yaml`).

## What protects a release build today

* `FirstPartyKeys.parse` (and `FirstPartyKeys.of`) throw
  `PlaceholderFirstPartyKeyError` in a product build (`dart.vm.product`, set by
  every Flutter release build) when any key is one of the TEST ONLY keys
  (`testOnlyKeyIds` in `packages/golpo_plugin_host/lib/src/trust/first_party_keys.dart`).
  A release build that loads the trust store therefore fails loudly instead of
  trusting the placeholder.
* Debug, profile and test runs accept the placeholder so development and the
  fixtures keep working.

There are no release build targets in the repository yet (add-open-distribution
adds them); when they exist, their CI job should also fail if
`first_party_keys.json` lists a key in `testOnlyKeyIds`.

## Bundled plugins are signed with it today

`tools/bundle-plugins.sh` (REF-209) signs the bundled packages in
`app/assets/plugins/` with this TEST ONLY key, because the app seeds only
first-party packages. Its index marks every entry `"placeholder": true`, so a
product build never lists them (`AssetBundledPluginCatalog`). Release packages
come from the owner-triggered signing pipeline of add-reference-plugins task 2.11 with
the production key; then the entries lose the flag.

## To replace the placeholder (owner)

1. Generate the production Ed25519 key pair offline; keep the private key out
   of the repository and of every CI configuration file; its only CI copy is the
   CircleCI context `golpo-first-party-key`, created by the owner, restricted to
   the owner and attached only to the signing job of that pipeline (an agent
   never creates or reads it).
2. Put its key id (`ed25519:` + unpadded base64url of the 32-byte public key)
   in `first_party_keys.json` in place of the placeholder.
3. Re-sign the bundled first-party plugins with it (task 2.11's signing pipeline;
   `make bundle-plugins` and its drift check use the placeholder).
4. Re-sign the revocation list `assets/trust/revoked.json` with it (see
   below). The list must always be signed by a key in
   `first_party_keys.json`.
5. Update `test/trust/trust_store_test.dart` ("is still the TEST ONLY
   development placeholder") and
   `app/test/platform/plugin_trust/first_party_keys_loader_test.dart`, which
   fail on purpose once the asset changes, and close this TODO.

## The revocation list is signed by this key

`packages/golpo_plugin_host/assets/trust/revoked.json` (PLG-503, design D9)
is the shipped revocation list. Its `sig` is the first-party key's Ed25519
signature over `golpo-revocation-list-v1\n` followed by the RFC 8785
canonical JSON of its `list` member (`RevocationList.messageToSign`); its
`keyId` names the signing key, which must be listed in
`first_party_keys.json`. Today it is the empty list at sequence 1, signed by
the TEST ONLY placeholder key with:

```
fvm dart run tools/plugin-fixtures/bin/sign_revocation_list.dart \
  --list <file holding the list object, or revoked.json itself> \
  --test-first-party-key \
  --out packages/golpo_plugin_host/assets/trust/revoked.json
```

**When the production key replaces the placeholder, the owner must re-sign
the list with it** (same command with `--seed-file <offline seed file>`
instead of `--test-first-party-key`, on the offline machine; the content and
`sequence` may stay the same). A list that does not verify under the shipped
keys is refused at launch: devices with an earlier verified list keep it,
and a fresh install runs with no verified list, which blocks every plugin
(fail closed). Two tests fail on purpose when the key changes and the list
was not re-signed: "verifies under the shipped first-party keys" in
`packages/golpo_plugin_host/test/trust/revocation_list_test.dart` and
`app/test/platform/plugin_trust/revocation_list_loader_test.dart`.

Every later list the owner releases (a new revocation) must have a higher
`sequence` than the last released one: the app refuses a lower sequence
(rollback, for example after an app downgrade) and a reused sequence with
other content, and keeps its last verified list instead.
