# Publishing the plugin SDK (maintainer runbook)

This page is for the owner of the npm organisation, not for plugin authors. It is not part of the plugin documentation site, and it is not in the SDK package. Plugin authors read [guides/publishing.md](guides/publishing.md).

Agents prepare and verify the package. Only the owner runs the commands marked **owner only** below. Nobody else runs `npm publish`, `npm login` or `npm token`, creates an npm token, or puts credentials in an `.npmrc` file that is committed.

## What the package is

The package is `@golpoaudio/plugin-sdk` (the `golpoaudio` npm organisation), source in `packages/plugin_sdk/`, licence MIT. It holds the `golpo-plugin` command, the harness, the types, the built documentation and the project template. `package.json` is ready to publish. It is not `private`. It sets `publishConfig.access` to `public`, because a scoped package is private by default. It names the repository, the directory in it and the documentation site.

## Before every release

Run these from the repository root, on a clean checkout of `main` at the commit you mean to release.

1. Run the whole SDK check. It lints, type-checks, runs every test, regenerates and compares the reference pages, and checks the package listing:

   ```sh
   npm --prefix packages/plugin_sdk ci
   npm --prefix packages/plugin_sdk run check
   ```

2. Run the package check. It builds the tarball in a temporary folder. It fails on any file that is not on its allowlist: no tests, fixtures, keys, `.env` files, source maps or internal documents. It fails on internal text too, such as a ticket id (`scripts/public-text.mjs`). Then it installs the tarball into an empty project and runs `golpo-plugin init`, `validate`, `build` and `test --conformance`:

   ```sh
   make sdk-pack-check
   ```

   It needs the npm cache or the network for the two dependencies of the package (`esbuild` and `markdown-it`). With neither, it fails and says so; it never passes without running the commands.

3. Read the file list once. This only reads; it publishes nothing:

   ```sh
   cd packages/plugin_sdk && npm pack --dry-run
   ```

4. Check that the version is the one you mean, and that the changelog or release notes say what changed (see "The version rule").

5. Check that the install steps are right (see "What the pages say about installing").

## Publishing (owner only)

These commands run from `packages/plugin_sdk/`, on your machine, signed in as a member of the `golpoaudio` organisation with permission to publish.

```sh
npm login
npm whoami
npm publish
```

- Turn on two-factor authentication for the account and for publishing (`npm profile enable-2fa auth-and-writes`). npm then asks for a one-time code at `npm publish`. Do not use a long-lived token on a shared machine.
- `npm publish` runs `prepack`, which builds `dist/`, `docs-dist/` and `docs-src/` again. It publishes with public access because of `publishConfig`; you do not need `--access public`.
- The first release was made from the `golpoaudio` organisation on npmjs.com.
- Make the GitHub release after the publish succeeds (see "The GitHub release"). The release is for people. The registry is the record.
- Check the result from a clean folder: `npm view @golpoaudio/plugin-sdk version` and then, in an empty project, `npm install --save-dev @golpoaudio/plugin-sdk` and `npx golpo-plugin --version`.

A published version cannot be changed or reused. If something is wrong, you publish a new version.

## The GitHub release

Every version on npm also gets a release on GitHub, so that plugin authors can read what is new. [sdk-v0.3.0](https://github.com/gamesbrainiac/golpo/releases/tag/sdk-v0.3.0) is an example. An agent makes it only when the owner asks for it.

- The tag is `sdk-v<version>`, on the exact commit that you published from. The title is `Plugin SDK <version>`.
- The text starts with the install command and the link to the guides. Then comes the section of this version from `packages/plugin_sdk/CHANGELOG.md`, which states the host API version.
- The attached file is the one that npm serves. Download it from the registry. Do not pack it again.
- The release is marked as the latest one. The test builds of the app on the same page are pre-releases, so they never take that mark.

Write the text to a file first. Then run these commands in an empty folder, with your version, commit and file:

```sh
npm pack @golpoaudio/plugin-sdk@0.3.0
gh release create sdk-v0.3.0 golpoaudio-plugin-sdk-0.3.0.tgz --repo gamesbrainiac/golpo --target <full commit> --title "Plugin SDK 0.3.0" --notes-file <file> --latest
```

## The version rule

Two version numbers are in play, and they are independent.

- The **package version** is the `version` in `packages/plugin_sdk/package.json`. It versions the SDK itself: the command line tool, the harness, the types and the documentation. It follows semantic versioning of that surface. A bug fix in the tool is a patch. A new command, option or helper is a minor. A change that breaks a plugin project's scripts or imports is a major. While the version starts with 0, a minor may break. The project template depends on `^0.2.0` (in `templates/default/package.json`), which covers only that minor. Raise it when you raise the minor.
- The **host API version** is `major.minor`, the `HOST_API` constant in `src/manifest/versions.ts` and the `apiVersion` that a plugin's `manifest.json` declares. It versions the contract between a plugin and the Golpo app. A plugin runs when its major equals the app's and its minor is not higher than the app's.

The two move for different reasons:

- A new host API minor needs an SDK release that targets it, so authors get its types. Make that a minor release of the package at least.
- An SDK release does not change the host API. The same host API version can ship in many package versions, and the package version says nothing about which apps run a plugin. Do not read `0.3.0` as API 0.3, or API 1.2 as package 1.2.
- A host API major version is a package major version too, because the types change.
- State the host API version in the release notes of every release. Add a section to `packages/plugin_sdk/CHANGELOG.md`, which the package ships. Its top version must equal `version` in `package.json` (`test/changelog.test.ts` checks it).

## If a release is bad

- Do not unpublish. npm allows it only for a short time after a publish and it breaks anyone who already depends on the version.
- Publish a fixed version, a patch, as soon as you can.
- Mark the bad version, so that npm warns everyone who installs it. This is **owner only**:

  ```sh
  npm deprecate @golpoaudio/plugin-sdk@0.1.1 "Broken package: use 0.1.2 or newer"
  ```

  A deprecated version stays installable. To remove the warning later, run the same command with an empty message.
- If a secret or a private file was in the tarball, treat it as leaked. Rotate the key first. Then deprecate the version, and ask npm support to remove it if you must. The package check exists to stop this; add the missing rule to `scripts/check-package.mjs` and a planted file for it to `test/sdk-pack-check.test.ts`.

## What the pages say about installing

[README.md](README.md), the install step of [guides/getting-started.md](guides/getting-started.md) and the top of `packages/plugin_sdk/README.md` install the SDK from npm. The README in the package is fixed at each release, so correct it before you publish. The tutorial check (`npm run test:tutorial`) runs offline: it builds the package file and uses it wherever a command of the tutorial names `@golpoaudio/plugin-sdk`. It therefore tests this repository's SDK, not the one on npm.
