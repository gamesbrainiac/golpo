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
manual, owner-started workflow (`openspec/config.yaml`).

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

## To replace the placeholder (owner)

1. Generate the production Ed25519 key pair offline; keep the private key out
   of the repository and out of CI.
2. Put its key id (`ed25519:` + unpadded base64url of the 32-byte public key)
   in `first_party_keys.json` in place of the placeholder.
3. Re-sign the bundled first-party plugins with it.
4. Update `test/trust/trust_store_test.dart` ("is still the TEST ONLY
   development placeholder") and
   `app/test/platform/plugin_trust/first_party_keys_loader_test.dart`, which
   fail on purpose once the asset changes, and close this TODO.
