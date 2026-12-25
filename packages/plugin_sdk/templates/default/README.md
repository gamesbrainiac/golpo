# __PLUGIN_NAME__

A Golpo search plugin, `__PLUGIN_ID__`, created by `golpo-plugin init`. It declares the `search`
capability and may fetch from `books.example.org` only. Replace the sample store calls in
`src/index.ts` with your own.

## Commands

Run them in this directory, after `npm install` has put `@golpoaudio/plugin-sdk` in `node_modules`. None of them needs the network: the sample answers come from `fixtures/`.

| Command | What it does |
| --- | --- |
| `npm run validate` | checks `manifest.json` with the rules and error codes of the Golpo app |
| `npm run build` | bundles `src/index.ts` into `plugin.js` and writes its hash to `bundle.sha256` |
| `npm run test` | builds, then runs the conformance suite against `fixtures/` and `conformance.json` |
| `npm run pack` | writes a `.golpo` package |
| `npm run sign -- --key <file>` | signs the package (create the key with `golpo-plugin keygen --out <file>`) |

Exit code 0 means success for each command.

## Files

- `manifest.json`: the id, version, capabilities and network domains. Changing the domains or
  capabilities means changing `src/index.ts` and `src/golpo-grants.d.ts` too.
- `src/index.ts`: the entry points, declared with `definePlugin`.
- `src/golpo-grants.d.ts`: the grants `definePlugin` and the types of `host.fetch` read.
- `fixtures/sample.json`: the recorded answers to the requests the plugin makes. The suite never
  uses the network, so every request the plugin makes needs a fixture.
- `conformance.json`: the sample search query and the id the suite asks `getDetails` for.
- `tsconfig.json`: type checking for editors. It finds `@golpoaudio/plugin-sdk` in `node_modules`, so run
  `npm install` first.
