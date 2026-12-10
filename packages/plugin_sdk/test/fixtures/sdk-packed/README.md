# SDK-packed sample (TEST ONLY)

Plugin packages written by the plugin SDK's `golpo-plugin pack` and `golpo-plugin sign`, from the
sources in `src/`:

- `unsigned.golpo`: `pack` of the sources, no signature.
- `signed.golpo`: the same sources signed (`golpo-plugin sign src`) with the **TEST ONLY**
  first-party fixture key, whose seed is public in
  `packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`, then packed. Never trust
  this key or these packages outside tests.

- Written by the "is current" test in `test/pack.test.ts`: `npm run fixtures:sdk-packed`
  regenerates them, and the test fails when they are stale. The archives are byte-reproducible
  (every entry stored, fixed timestamps and modes), so the test compares bytes.
- Run through the app's real installer pipeline in
  `packages/golpo_plugin_host/test/install/sdk_packed_sample_test.dart`, which proves that a package
  the SDK packs is accepted with the right trust and that tampered copies are rejected (task REF-109).
