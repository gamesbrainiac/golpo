# Build a search plugin

This walkthrough builds a search plugin from an empty folder, with the project that `golpo-plugin init` writes. It
takes you through `init`, `validate`, `build`, `test --conformance`, `keygen`, `pack --sign` and `verify`.

Run the commands in order, in one terminal. Nothing needs the network: the sample store's answers come from `fixtures/`.

The commands are written as `golpo-plugin`. In a project that has the SDK installed, write `npx golpo-plugin`. Before you have a
project, run it with `npx --yes --package @golpoaudio/plugin-sdk golpo-plugin`, as the getting-started tutorial shows
(`golpo-plugin docs`, or <https://nafiulis.me/golpo/>).

## 1. Check the SDK

```sh
golpo-plugin --version
```

The version of the SDK. Plugins declare the host API minor they target, `apiVersion` `1.0` in this walkthrough.

## 2. Create the project

```sh
golpo-plugin init books --id org.example.books --name "Example Books"
cd books
```

`init` writes the template into a new folder called `books`. `--id` is the plugin's id and must be a valid id; the same
rules as the app apply. `--name` is the display name. A folder that exists and is not empty is refused, and nothing is
written. The rest of the commands run inside `books`.

## 3. Implement search

The template already has a working `search` in `src/index.ts`. It calls `host.fetch` for the store's search URL,
turns a non-200 answer into a `network` error, and maps each result to a `BookItem`. `getDetails` is written the same
way. The template also declares the network domain in `manifest.json` and in `src/golpo-grants.d.ts`, and records the
store's answers in `fixtures/sample.json`.

To use your own store, change `BASE_URL` and the mapping in `toItem`, then change the domain in the manifest and in the
grants file, and record a fixture for each URL the plugin requests. The commands below use the sample store, so they run
as written.

## 4. Validate the manifest

```sh
golpo-plugin validate
```

Checks `manifest.json` with the app's rules and error codes. Exit code 0 means it is valid.

## 5. Build the bundle

```sh
golpo-plugin build
```

Bundles `src/index.ts` into `plugin.js` and writes its SHA-256 into `manifest.json`, so the package states which bundle it
contains.

## 6. Run the conformance suite

```sh
golpo-plugin test --conformance
```

Runs the suite against `fixtures/` and the sample query in `conformance.json`, with no network. Each check prints PASS or
FAIL, and the summary line gives the totals. Exit code 0 means every check passed.

## 7. Make a signing key

```sh
golpo-plugin keygen --out signing.key
```

Writes the private key to `signing.key` and the public key to `signing.key.pub`, and prints the key id. The template's
`.gitignore` already excludes `*.key`. Keep the private key out of version control.

## 8. Pack and sign

```sh
golpo-plugin pack --sign --key signing.key
```

Writes `org.example.books-0.1.0.golpo` in this folder, the manifest and bundle plus a signature made with the key.

## 9. Verify the package

```sh
golpo-plugin verify org.example.books-0.1.0.golpo
```

Checks the package's manifest and bundle, then the signature, and prints the key id. It also says that the app gives
first-party trust only to keys in its own keyring, and that any other package is unverified.
