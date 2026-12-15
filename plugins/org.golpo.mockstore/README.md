# Mock store plugin (org.golpo.mockstore)

A reference Golpo plugin for the repository's test store (`tools/mock-store/`). It signs in with the store's
OAuth flow, shows the account, searches, acquires titles with credits and returns protected download descriptors.
It talks only to `mock-store.golpo.test`, which only development machines and CI resolve.

It is not a release plugin: release builds never include it, and it is signed with a development publisher key,
so the app shows it as unverified.

**Status: in progress.** `signIn`, `getAccount`, `search`, `getDetails` and `acquire` are implemented (REF-504 to REF-509); `getDownload` and `signOut` reject with a plugin fault ("not implemented yet"). REF-503 records the
fixtures in `fixtures/`; REF-504 to REF-513 implement the entry points.

## Settings

`marketplace` (us, uk, de; default us) is sent with the catalogue, title and purchase requests; `quality` (standard,
high; default high) is sent with the licence request. Both are read on every call, so a change applies to the next call.
The plugin declares no spend-confirmation setting and no Wi-Fi or network-type setting: the spend confirmation is a
host concern (the host always shows it before `acquire` is called, with no setting that skips it) and Wi-Fi-only
downloading is a host concern (the host's per-plugin network setting).

## Layout

| Path | Content |
| --- | --- |
| `manifest.json` | id, capabilities `account`, `search`, `source`; `permissions.network` and `permissions.signIn` both `mock-store.golpo.test`; `secureStorage: true`; settings `marketplace` and `quality` |
| `src/index.ts` | `definePlugin` with the seven entry points |
| `src/signin.ts`, `src/keys.ts` | PKCE sign-in; the secure-storage key names (`access_token`, `refresh_token`, `access_expires_at`) |
| `test/` | offline vitest tests (`npx vitest run`) |
| `src/golpo-grants.d.ts` | the grants the types read; equal to the manifest |
| `fixtures/` | recorded answers to `host.fetch` (REF-503) |
| `scripts/sign-dev.sh` | builds, signs, packs and verifies the development package |
| `keys/` | the development publisher key, generated on first use, git-ignored |

## Commands

The plugin uses the SDK in `packages/plugin_sdk` through a `file:` link, so install once with no network:

```sh
make setup                                          # or: npm --prefix packages/plugin_sdk ci (builds the CLI)
npm --prefix plugins/org.golpo.mockstore install    # links the SDK into node_modules
cd plugins/org.golpo.mockstore
npx golpo-plugin validate                           # checks manifest.json
npx golpo-plugin build                              # bundles src/ to plugin.js and writes bundle.sha256
sh scripts/sign-dev.sh                              # build, sign, pack, verify into build/
```

`sign-dev.sh` makes `keys/dev-publisher.key` with `golpo-plugin keygen` the first time it runs. The private key
never leaves that file (owner-only permissions) and is never committed. CI can instead set `GOLPO_PLUGIN_KEY` to
the key file's contents. The signing works on a copy, so the committed `manifest.json` is not changed.

The bundle's entry points are checked by `packages/plugin_sdk/test/reference-mock-store.test.ts`, which runs in
`make check` through the SDK's test suite.
