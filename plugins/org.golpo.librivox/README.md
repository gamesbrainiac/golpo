# LibriVox plugin (`org.golpo.librivox`)

The first-party reference plugin for LibriVox, a catalogue of free public-domain audiobooks. It declares
the `search` and `source` capabilities and has no account. It may reach `librivox.org` and the archive's
servers (`archive.org`, `*.archive.org`, `*.us.archive.org`, `*.ca.archive.org`) and nothing else.

**Status: `search` works.** `getDetails` and `getDownload` still reject with `plugin-fault` "not implemented yet"
(REF-206, REF-207); error mapping, rate limiting and offline behaviour are REF-205.

`search` (`src/search.ts`):

- A title query sends `title=<text>`; an author query sends `author=<surname>` (the catalogue matches surnames
  only, so "Bram Stoker" is sent as `Stoker`); both together go in one request. Values are percent-encoded as
  UTF-8 by hand (`src/text.ts`; the sandbox has no `URL`).
- A several-word text that matches no title is asked once more as an author name (at most 2 requests a call).
- The catalogue's "not found" answer (an error-shaped body) is an empty page. A record without a usable id or
  title is dropped and one short `host.log.warn` says how many; the rest are kept (`src/records.ts`).
- Pages hold up to 20 items. A full page returns `nextPage` (`lv1.<query|author>.<offset>`); the token is
  validated strictly and a bad one is refused before any request.
- No `coverUrl`: the feed has no cover field, and the plugin does not guess one.

Tests: `npx vitest run` (the gate runs them). They use the recorded fixtures and need no network.

## Layout

- `manifest.json`: id, name, version, capabilities, network domains, `secureStorage: false`, bundle and icon.
- `src/index.ts`: the entry points, declared with `definePlugin`. `src/golpo-grants.d.ts` states the same
  grants for the types.
- `fixtures/`: recorded and synthetic answers to `host.fetch` (see its README).
- `test/`: vitest tests, run with `npx vitest run`.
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
