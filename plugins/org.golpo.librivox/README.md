# LibriVox plugin (`org.golpo.librivox`)

The first-party reference plugin for LibriVox, a catalogue of free public-domain audiobooks. It declares
the `search` and `source` capabilities and has no account. It may reach `librivox.org` and the archive's
servers (`archive.org`, `*.archive.org`, `*.us.archive.org`) and nothing else.

**Status: skeleton.** The three entry points (`search`, `getDetails`, `getDownload`) reject with
`plugin-fault` "not implemented yet". Recording the fixtures in `fixtures/` is REF-203; implementing each
entry point is REF-204 to REF-207.

## Layout

- `manifest.json`: id, name, version, capabilities, network domains, `secureStorage: false`, bundle and icon.
- `src/index.ts`: the entry points, declared with `definePlugin`. `src/golpo-grants.d.ts` states the same
  grants for the types.
- `fixtures/`: recorded answers to `host.fetch` (empty until REF-203).
- `icon.svg`: the plugin icon.
- `scripts/sign-dev.sh`: builds, signs and packs the plugin with a development key.

## Commands

Install once, then run the commands in this directory. None of them needs the network.

```sh
npm --prefix ../../packages/plugin_sdk ci   # builds the SDK's dist/ on install
npm install                                 # links the SDK as a dev dependency (file: path)
npx golpo-plugin validate                   # checks manifest.json
npx golpo-plugin build                      # bundles src/index.ts into plugin.js
npm run sign:dev                            # builds, signs and packs with the development key
```

`npm run sign:dev` writes `dist/org.golpo.librivox-dev.golpo`. Its key is generated on first use into
`.dev-keys/dev-signing.key` (git-ignored, never the first-party key, and never printed). The build runs in a
scratch copy, so the committed `manifest.json` keeps its empty bundle hash.

The SDK is linked with a relative `file:` path (`../../packages/plugin_sdk`), so the project has no absolute
paths. `tsconfig.json` maps `@golpo/plugin-sdk` to the same SDK directory for editors.

The copy the app ships is to be produced by `make bundle-plugins` (REF-209); that target does not exist yet.
