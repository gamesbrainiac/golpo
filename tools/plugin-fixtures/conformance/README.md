# Inputs of the SDK's conformance run of the fixture plugin

The plugin SDK's conformance suite (`golpo-plugin test --conformance`,
`packages/plugin_sdk/src/conformance/`) is proven against the runtime's
well-behaved fixture plugin, `packages/golpo_plugin_host/test/fixtures/conformance/`
(`plugin.js` and `manifest.json`, id `test.conformance.store`), which talks HTTP to
the Dart mock store. The suite runs offline, so this directory holds what the plugin
needs to run there:

- `conformance.json`: the sample queries, ids and expected errors of the run (the
  author's inputs; format in `packages/plugin_sdk/src/conformance/config.ts`).
- `fixtures/mock-store.json`: the replay fixtures for `host.fetch`, in the SDK's
  fixture format.

`fixtures/mock-store.json` is generated, never edited: the Dart test
`packages/golpo_plugin_host/test/gateway/conformance_replay_test.dart` sends the
requests of the suite's run to the real mock store (`test/support/mock_store.dart`)
through the app's real fetch service and writes what comes back. The test fails when
the committed file differs from a fresh recording, so a change to the store shows up
there. To rewrite it:

```
cd packages/golpo_plugin_host
GOLPO_WRITE_CONFORMANCE_FIXTURES=1 fvm dart test test/gateway/conformance_replay_test.dart
```

A change to the plugin that makes it send a request no fixture answers fails the
`bundle.fixtures` check in `packages/plugin_sdk/test/conformance.test.ts`; add the
request to the list in the Dart test and record again. Two values the store makes up
on every run are replaced by constants (the access token and every `expiresAt`);
nothing else is edited.
