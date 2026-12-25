# Open Library plugin (`org.golpo.openlibrary`)

The first-party reference plugin for Open Library (openlibrary.org), used to enrich imported books. It declares
only the `metadata` capability (`lookupMetadata`) and has no account. It may reach `openlibrary.org` and
`covers.openlibrary.org` and nothing else. It never sends anything but the title, the authors and an ISBN.

**Status: ISBN lookup done (REF-303).** `lookupMetadata` validates the ISBN (10 or 13, hyphens and spaces ignored),
fetches the edition (confidence 1) and otherwise calls `lookupByText` (`src/text.ts`), which still rejects with
`plugin-fault` until REF-304. The remaining work is REF-304 (title and author), REF-305 (candidate fields and covers) and REF-306
(error mapping, rate limiting, offline cache). Until then the tests use the recorded fixtures only.

## Layout

- `manifest.json`: id, name, version, the `metadata` capability, the two network hosts, `secureStorage: false`,
  bundle and icon.
- `src/index.ts`: the entry point, declared with `definePlugin`. `src/golpo-grants.d.ts` states the same grants
  for the types.
- `fixtures/`: recorded and synthetic answers to `host.fetch` (see its README).
- `icon.svg`: the plugin icon (an original drawing, not Open Library's logo).
- `scripts/sign-dev.sh`: builds, signs and packs the plugin with a development key.

The SDK tests of the project are in `packages/plugin_sdk/test/open-library-plugin.test.ts`; the plugin's own tests
are in `test/` (`npx vitest run`) and replay `fixtures/` offline.

## Commands

Install once, then run the commands in this directory. None of them needs the network.

```sh
npm --prefix ../../packages/plugin_sdk ci   # builds the SDK's dist/ on install
npm install --prefer-offline                # links the SDK as a dev dependency (file: path)
npx golpo-plugin validate                   # checks manifest.json
npx golpo-plugin build                      # bundles src/index.ts into plugin.js
npm run sign:dev                            # builds, signs and packs with the development key
```

`npm run sign:dev` writes `dist/org.golpo.openlibrary-dev.golpo`. Its key is generated on first use into
`.dev-keys/dev-signing.key` (git-ignored, never the first-party key, and never printed). The build runs in a
scratch copy, so the committed `manifest.json` keeps its empty bundle hash.

The SDK is linked with a relative `file:` path (`../../packages/plugin_sdk`), so the project has no absolute
paths. `tsconfig.json` maps `@golpoaudio/plugin-sdk` to the same SDK directory for editors.
