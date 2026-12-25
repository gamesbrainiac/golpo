---
title: Getting started
targets: "1.2"
---

# Getting started

This tutorial takes you from an empty folder to a signed search [plugin](glossary.md#plugin). You install the plugin SDK and create a project with `golpo-plugin init`. Then you read its `search` [entry point](glossary.md#entry-point), test it, build it, make a signing key, pack and sign the package, and verify it.

Every command below is a real command, and the output under it is real output. The tutorial check runs each command in order in a clean folder, with no network, and compares the output with the page. The sample store's answers come from `fixtures/`, never from the network. Run the commands in order in one terminal.

You need Node.js 22.13 or newer and a checkout of the Golpo repository.

## How to read the output

The check compares each command's output with the block under it, line by line. It makes two changes first. It shows the folder you work in as `<work>`, and it ignores white space at the end of a line. A line with `{{name}}` in it matches any text at that place. It is for a value that differs on each run, such as a time or a key id. Your paths and keys will differ from the ones shown.

## 1. Install the SDK

The SDK is published to npm as `@golpoaudio/plugin-sdk`. From a registry, a project installs it with:

```sh
npm install --save-dev @golpoaudio/plugin-sdk
```

**The package is not on npm yet.** Until the first release, that command fails. The route that works is to build the package file from the repository, as below. Once the first release is out, the registry command replaces the package-file one, and nothing else in this tutorial changes.

Note: install from source. Build the package file in the repository, in `packages/plugin_sdk/`, and copy it to your working folder:

```sh
npm run build
npm pack
```

`npm pack` writes `golpoaudio-plugin-sdk-0.1.0.tgz`. The tutorial check does this for you: it puts the file in the working folder before the first step. The commands below expect the file in the folder where you run them.

The SDK has a command line tool, `golpo-plugin`. A project gets it from the SDK, which it lists as a dependency. Before a project exists, run the tool from the package file. This creates the project in step 2.

## 2. Create the project

```sh run
npx --yes --package ./golpoaudio-plugin-sdk-0.1.0.tgz golpo-plugin init books --id org.example.books --name "Example Books"
```

```text output
created books (org.example.books, Example Books):
  README.md
  conformance.json
  fixtures/sample.json
  .gitignore
  manifest.json
  package.json
  src/golpo-grants.d.ts
  src/index.ts
  tsconfig.json
  .claude/skills/golpo-plugin/SKILL.md
  .agents/skills/golpo-plugin/SKILL.md

Next, in that directory:
  cd books
  npm install        # installs @golpoaudio/plugin-sdk, which provides golpo-plugin
  npm run validate   # checks manifest.json
  npm run build      # bundles src/index.ts into plugin.js
  npm run test       # runs the conformance suite offline
```

`--id` is the plugin's id and `--name` is its display name. The two `SKILL.md` files are the same skill for an AI agent that helps you write the plugin, one folder for each agent tool. The project holds no path of your machine. It names the SDK as a dependency, so you can move it or share it. Go into the folder and install the SDK from the package file:

```sh run
cd books
npm install --save-dev ../golpoaudio-plugin-sdk-0.1.0.tgz
```

```text output
added {{count}} packages in {{time}}
```

Because the SDK comes from a file, npm records the path of that file in `package.json`. Until the first release, edit that path if you move the file. Now `golpo-plugin` is in the project:

```sh run
npx golpo-plugin --version
```

```text output
0.1.0
```

## 3. Implement search

The project already has a working `search` entry point in `src/index.ts`. It asks the store for the query. It turns a store answer that is not HTTP 200 into a `network` error, and maps each result to a book item.

```sh run
sed -n '/async search/,/^    },/p' src/index.ts
```

```text output
    async search(query, page): Promise<SearchPage> {
      void page;
      const response = await host.fetch(`${BASE_URL}/search?q=${encodeURIComponent(query.text)}`, { responseType: 'json' });
      if (response.status !== 200) throw host.PluginError('network', `the store answered search with HTTP ${response.status}`);
      const answer = response.body as unknown as SearchAnswer;
      return { items: answer.results.map(toItem), nextPage: null };
    },
```

To use your own store, change `BASE_URL` and the mapping in `toItem`. Then change the network domain in `manifest.json` and in `src/golpo-grants.d.ts`, and record a fixture in `fixtures/sample.json` for each address the plugin requests. The commands below use the sample store, so they run as written. See [security](security.md) before you ask for more permissions.

## 4. Validate the manifest

```sh run
npx golpo-plugin validate
```

```text output
<work>/books/manifest.json: valid (org.example.books 0.1.0)
```

`validate` checks `manifest.json` with the rules of the app. Exit code 0 means the [manifest](glossary.md#manifest) is valid.

## 5. Build the bundle

```sh run
npx golpo-plugin build
```

```text output
built plugin.js: 5813 bytes (5.7 KB)
sha256: {{sha256}}
updated <work>/books/manifest.json
```

`build` bundles `src/index.ts` into `plugin.js`. It writes the bundle's SHA-256 into `manifest.json`, so the package states which bundle it holds.

## 6. Test the plugin

```sh run
npx golpo-plugin test --conformance
```

```text output
Conformance of org.example.books 0.1.0: search

bundle
  PASS  bundle.load          The bundle evaluates in the sandbox without an error, a CPU or a memory fault
        . evaluated; exports getDetails, search
  PASS  bundle.fixtures      Every host.fetch request the plugin makes is answered by a recorded fixture
        . 3 request(s), all answered by fixtures
  PASS  bundle.host-members  The bundle uses only host members its manifest grants
        . every host member the bundle names is granted by the manifest

search
  PASS  search.entry-points    The bundle exports search, getDetails as global functions
  PASS  search.result-shape    Every result passes the app's contract validators (a rejection fails, dropped fields warn)
  PASS  search.error-taxonomy  Failures are host.PluginError with auth-required, not-entitled, rate-limited or network; anything else is a plugin fault
  PASS  search.limits          Calls stay within the sandbox limits: CPU budget, deadline, heap and result size
  PASS  search.stable-ids      The same query returns the same ids in the same order
        . 1 item id(s) identical across two calls
  PASS  search.paging          The page token a result names returns the next page, never the same page again
        . search returned a single page: paging was not exercised (point the sample query at one with several pages to cover it)

Conformant: 9 passed, 0 failed, 0 skipped, 0 warnings
```

The suite runs your bundle in the same [sandbox](glossary.md#sandbox) as the app. It answers every `host.fetch` call from `fixtures/` and runs the sample query in `conformance.json`. Each check prints PASS or FAIL. Exit code 0 means every check passed.

## 7. Make a signing key

```sh run
npx golpo-plugin keygen --out signing.key
```

```text output
wrote private key signing.key (readable only by you; keep it secret and out of version control)
wrote public key id signing.key.pub
public key: {{public-key}}
key id: ed25519:{{public-key}}
```

`keygen` writes the private key to `signing.key` and the key id to `signing.key.pub`. The `.gitignore` that `init` wrote already excludes `*.key`. Keep the private key out of version control. See [publishing](publishing.md#signing-keys) for key custody.

## 8. Sign and pack

```sh run
npx golpo-plugin sign --key signing.key
```

```text output
added keyId to <work>/books/manifest.json
signed <work>/books/manifest.json
wrote <work>/books/signature
key id: ed25519:{{public-key}}
bundle sha256: {{sha256}}
```

`sign` adds your key id to `manifest.json` and writes a `signature` file beside it. The signature covers the manifest, and the manifest holds the bundle hash. After you change any file, build and sign again.

```sh run
npx golpo-plugin pack
```

```text output
packed <work>/books/org.example.books-0.1.0.golpo: 6849 bytes
files: manifest.json (550 bytes), plugin.js (5813 bytes), signature (174 bytes)
bundle sha256: {{sha256}}
signed by key id: ed25519:{{public-key}}
```

`pack` writes `org.example.books-0.1.0.golpo`. It holds the manifest, the bundle and the signature. `pack --sign --key signing.key` does both steps at once.

## 9. Verify the package

```sh run
npx golpo-plugin verify org.example.books-0.1.0.golpo
```

```text output
<work>/books/org.example.books-0.1.0.golpo: valid (org.example.books 0.1.0)
  signed by key id: ed25519:{{public-key}}
  the signature verifies; the app gives first-party trust only to keys in its own keyring, otherwise the package is unverified
  bundle: plugin.js, 5813 bytes, sha256 {{sha256}}
```

`verify` checks the package the way the app does. Exit code 0 means the app would accept it. The app gives the first-party [trust level](glossary.md#trust-level) only to keys in its own keyring, so your plugin installs as unverified. This is correct for a plugin you sign yourself. See [security](security.md) for what the user sees.

## 10. Install it in the app

This step needs an Android device or emulator and a build of the open edition of the app. Golpo has two editions. The store edition installs only the plugins bundled in it, so it cannot install yours. The open edition installs a plugin from a file, a link or a QR code. The steps below describe a build from the Golpo repository.

1. Build and install the open edition: `make install-android-open`. To test against the repository's mock store, build the development build with `make build-android-dev` instead. The mock store README in `tools/mock-store/README.md` says how to run the store and reach it from an emulator.
2. In the app, open Settings, then Plugins, then Add plugin.
3. Use one of three controls. "Install from link" takes the address of a `.golpo` package, or of a repository whose latest release holds one. "Scan a QR code" shows only when the device can scan. "Choose a package file" picks the `.golpo` file you made in step 8. The ways to host a package are in [publishing](publishing.md#distributing-without-a-registry).

The app checks the hash, the signature and the manifest rules again. Then it asks the user to confirm the permissions your manifest declares. You signed the package with a test key, so the app shows the plugin as unverified. The confirmation names the risk, and the user must tick "I understand the risk" before the plugin installs. This is correct for a plugin you sign yourself.

This guide does not cover iOS.

## Next steps

- [Publishing a plugin](publishing.md): versions, updates and where to host the package.
- [Security, privacy and sandbox](security.md): what a plugin may do.
- [Troubleshooting](troubleshooting.md): what an error code means.
