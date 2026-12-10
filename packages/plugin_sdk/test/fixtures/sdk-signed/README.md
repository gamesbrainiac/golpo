# SDK-signed sample (TEST ONLY)

An unpacked plugin package signed by the plugin SDK's `golpo-plugin sign` with the
**TEST ONLY** "unknown publisher" fixture key, whose seed is public in
`packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`. Never trust
this key or this package outside tests.

- Written by the "SDK-signed sample is current" test in `test/sign.test.ts`:
  `npm run fixtures:sdk-sample` regenerates it, and the test fails when these
  files are stale.
- Verified by the app's installer in
  `packages/golpo_plugin_host/test/install/sdk_signed_sample_test.dart`, which
  proves that a package signed by the SDK is accepted by the app (task REF-108).

`manifest.json` is deliberately not in canonical form (tabs, member order,
escapes, numbers spelled several ways), so the signature only verifies when both
sides canonicalise identically.
