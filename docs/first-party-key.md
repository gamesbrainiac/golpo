# The key that signs Golpo's own plugins

**Status: open. The owner has not made this key yet. Until then no release build has working plugins of its own.**

Golpo trusts a plugin as its own ("first-party") only when it is signed with one key. The app holds the public half of that
key in `packages/golpo_plugin_host/assets/trust/first_party_keys.json`. Today that file holds a **TEST ONLY** key
(`ed25519:7x9BFvdpmnyzXl-z2mS35NvLYY2j8mvVdLGpidwtB7w`), whose private half is public in
`packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`: anyone can sign with it. So a release build refuses it
(`PlaceholderFirstPartyKeyError`, `testOnlyKeyIds` in `packages/golpo_plugin_host/lib/src/trust/first_party_keys.dart`), and
with it LibriVox, Open Library and Audnexus. Debug and test builds accept it, so development goes on.

The real key is made and used **by the owner alone, on the owner's Mac**. No hosted service holds it or signs with it, and no
agent makes, reads or uses it (`openspec/config.yaml`).

## Do it once: make the key and put it into the app

About 15 minutes. It is a third key beside the two of [the release key](releasing.md#the-release-key-create-it-back-it-up-use-it-task-27),
and it is kept in the same way: in the same folder, with the **same password** (the tool calls it a passphrase), with a second
copy on the same USB stick. Make those two first: that page says how to choose the password and what to write on paper.

Use the Terminal app, opened by you, in the Golpo folder, with no uncommitted changes there. While you type the password,
Terminal shows nothing. The text under a command is what you should see; `…` stands for text that differs. If you see
something else, stop and look at the table below.

**Practise** (optional, needs no key and changes nothing). It signs the plugins with the TEST ONLY key into a temporary
folder. It works until step 3 is done; after that, practise with your own key and `DRY_RUN=1`.

```sh no-check
make sign-first-party DRY_RUN=1 KEY=packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json
```
```text
sign-first-party: PRACTICE RUN, nothing in the project was changed. Signed with ed25519:7x9B… (TEST ONLY)
```

### Create the key

1. Name the folder of the keys. Do this again in every new Terminal window.

   ```sh no-check
   KEYS="$HOME/golpo-keys"
   ```

2. Make the key. It asks for the password twice.

   ```sh no-check
   tools/release/sign-first-party.sh new-key --key "$KEYS/golpo-first-party.key"
   ```
   ```text
   New passphrase for the first-party plugin key (nothing is shown while you type):
   The same passphrase again:
   sign-first-party: made …golpo-first-party.key, encrypted. Its public half is ed25519:…
   ```

### Put the public half into the app

3. Write the public half into the app's file. The public half is no secret. **Type the password from the paper.**

   ```sh no-check
   tools/release/sign-first-party.sh app-key --key "$KEYS/golpo-first-party.key" > packages/golpo_plugin_host/assets/trust/first_party_keys.json
   ```
   ```text
   Passphrase of the first-party plugin key (nothing is shown while you type):
   sign-first-party: the key opens; its public half is ed25519:…
   ```

4. Sign the list of withdrawn plugins again (it is empty today). Without this step **a new installation runs no plugin at
   all**, because the app does not accept a list that another key signed.

   ```sh no-check
   tools/release/sign-first-party.sh revocations --key "$KEYS/golpo-first-party.key"
   ```
   ```text
   sign-first-party: PASS: signed the revocation list (sequence 1) with ed25519:…, the key in the app
   ```

### Back it up, and prove the copy

5. Put the USB stick in, name it, and copy the key file to it.

   ```sh no-check
   STICK="/Volumes/GOLPO-KEYS"
   ```

   ```sh no-check
   cp "$KEYS/golpo-first-party.key" "$STICK/"
   ```

6. Eject the stick, pull it out, wait ten seconds and put it in again. Then open **the copy**, with the password from the
   **other** sheet of paper, and compare it with the app. Only `SAME PLUGIN KEY` means that the copy is good.

   ```sh no-check
   tools/release/sign-first-party.sh app-key --key "$STICK/golpo-first-party.key" | diff - packages/golpo_plugin_host/assets/trust/first_party_keys.json && echo "SAME PLUGIN KEY"
   ```
   ```text
   SAME PLUGIN KEY
   ```

   Do this step again every year, with both files, when you check the other keys.

Now sign the plugins (next section). Then commit everything together, and tell the lead that the key is in the app. No test
has to change: `make check` stays green with your key.

## Sign the plugins

Do this once after the key is in the app, and after that **only before a release**, when a plugin has changed since you last
signed. Between releases you need not do anything. `make check` still passes and names the plugins that wait for you:

```text
bundle-plugins: NOTICE: the owner has to sign before the next release: org.golpo.openlibrary
```

You cannot forget it: `make release-prepare` and `make bundle-plugins RELEASE=1` refuse, and name the plugins, until every
plugin of the finished app is signed with your key and is what the sources give.

1. Sign. It builds the plugins first and asks for the password after that.

   ```sh no-check
   make sign-first-party KEY="$KEYS/golpo-first-party.key"
   ```
   ```text
   sign-first-party: building the plugins
   Passphrase of the first-party plugin key (nothing is shown while you type):
   sign-first-party: PASS: signed with ed25519:…, the key in the app
     signed: org.golpo.librivox …
     signed: org.golpo.openlibrary …
   sign-first-party: the files are in …/build/first-party
   sign-first-party: next: make bundle-plugins RELEASE=1
   ```

2. Take them into the app. This checks every file again and needs no password.

   ```sh no-check
   make bundle-plugins RELEASE=1
   ```
   ```text
   bundle-plugins: took the signed plugins of …/build/first-party into …/app/release_plugins …
   ```

3. Commit what changed. (`git status` shows it: the files in `app/release_plugins`, `app/store_plugins` and `app/assets/plugins`, and the first time also the two files in
   `packages/golpo_plugin_host/assets/trust`.) `build/first-party` is not part of the project and is never committed.

**Project Gutenberg** is never signed: no finished version of Golpo has it (your decision of 2026-12-27). It is not in
`app/release_plugins`. It stays in `app/assets/plugins`, so development builds keep it.

The mock store plugin is for development only and is never signed.

### Two folders: one for releases, one for development

| Folder | Holds | Goes into |
|---|---|---|
| `app/release_plugins` | LibriVox, Open Library and Audnexus, signed by you. An empty list until your key exists. | every **release** build |
| `app/assets/plugins` | all four plugins, always what the sources give now | every other build (debug, profile, tests) |

Audnexus is in the open edition only. So `app/store_plugins` holds one more list for each folder (`release.json`, `development.json`):
the same list without Audnexus. A build of the store edition takes that list, and only the packages it names. `make bundle-plugins`
writes both.

The build itself swaps the folders: `app/android/app/build.gradle.kts` for Android and `app/ios/release_plugins.sh` for the
iPhone. So it does not matter which command starts a release build, there is no step to forget, and no file of the project
changes during a build. The signed plugins are committed because they are public files without a secret, and because a release
can then be built again from its commit alone.

What each kind of build holds:

| Build | Plugins |
|---|---|
| debug or profile, also a TestFlight build made as a profile build | all four; the store edition without Audnexus |
| release, while the app holds the TEST ONLY key | none, only an empty list |
| release, with your key in the app | the three that you signed; the store edition without Audnexus |
| release by a stranger from this source | the same as yours: none today, and your signed plugins once they are committed. No key is needed to build. With a key of their own in the app, the app refuses them, because another key signed them |

The project's own release commands (`make release-android-open`, `make release-ios-open`, `make guard-flavours`,
`make guard-dev-trust`) stop before they build when `app/release_plugins` does not fit the key in the app, and look into the
finished file afterwards: it must hold exactly the files of `app/release_plugins` that its edition has, and no file named
`org.golpo.gutenberg.golpo` or `org.golpo.mockstore.golpo`.

### Between two releases: development builds

Nobody needs your key to try a changed plugin. `make bundle-plugins` (without `RELEASE=1`) puts it into `app/assets/plugins`,
signed with the TEST ONLY key and marked `"placeholder": true`; the plugins that did not change keep your signature. That is
committed like any other change. `app/release_plugins` stays as you last signed it. A TEST ONLY signature is worth nothing in a
finished app: only a **development** build accepts that key beside yours (`FirstPartyKeys.ofApp`). Which kind of build it is
gets fixed when the app is compiled, so nothing in a finished app can switch it on. A finished app treats the TEST ONLY key as
withdrawn: it installs nothing with it, and switches such a plugin off when it is installed over a development app.

A phone that ran the changed plugin may keep it, and say "different publisher", when a development build later brings the
signed one: remove the plugin in Settings and install it again.

## When it says no

Nothing in the project is changed by a command that refuses.

| What you see | What to do |
|---|---|
| `no key file was named` | Add `KEY="$KEYS/golpo-first-party.key"`. |
| `is not a file` | This Terminal window does not know the folder: do step 1 of "Create the key", then the command again. |
| `can be read by others` | Do what the message says: `chmod 600` and the name of the file. |
| `lies inside a git working tree` | The key file is in a project folder. Move it to `golpo-keys`; if it was ever committed, make a new key. |
| `is NOT ENCRYPTED`, `not an encrypted PKCS#8 file` or `does not hold exactly one PEM key` | This is another file than step 2 made. |
| `the app still holds the TEST ONLY key` | Do step 3 and 4 first. |
| `this is the TEST ONLY key` | That key only practises: add `DRY_RUN=1`, or name your own key. |
| `this is not the key in the app` | You named another key, perhaps `golpo-release.key`. Never change the app's file to make it match. |
| `is never part of a finished version` | The file of Project Gutenberg is among the signed plugins. Delete it from the folder that the message names; if that is `build/first-party`, delete the folder and sign again. |
| `the passphrase is wrong` | A typing mistake: do the command again. |
| `first_party_keys.json is missing or does not hold a public key` | Step 3 stopped half way and left the file empty. Do step 3 again. |
| `the plugin SDK is not built`, `older than its sources` or `… is missing; run 'npm …` | Do the command that the message names. |
| `there are no signed plugins`, `is not ready for a release`, `not what the sources give now` or `is not signed yet` | Sign again (previous section), then `make bundle-plugins RELEASE=1`. |
| `is stale or missing; run 'make bundle-plugins'` | A plugin changed: do that. No key is needed. |
| `there is no release bundle yet` | The app still holds the TEST ONLY key: do "Do it once" first. |
| `app/release_plugins is not ready for a release build` | The lines above it say why. Sign (previous section), then `make bundle-plugins RELEASE=1`. |

## Where the key and the password go

The key file stays encrypted where it is; it is read, never copied. All programs that the command starts have ended before it
asks for the password. From then on one program does everything: it holds the password until the key is open and then
overwrites it, and it holds the open key until it ends, a moment later. Neither is in an argument, an environment variable, a
file or the output. What could still see them is what could see [the other keys](releasing.md#signing-task-25-only-the-owner-on-the-owners-mac):
a program that records the keyboard or reads the memory of others, and a changed copy of this script. Read what changed in
`tools/release/` and `tools/bundle-plugins.sh` before you sign.

## Withdraw a plugin or a key

`packages/golpo_plugin_host/assets/trust/revoked.json` is the list of plugins, packages and keys that the app must switch off. It
reaches people only with an app release. To change it, edit the part named `list`, raise `sequence` by one, and sign it with
step 4 above. The app refuses a lower `sequence` than one it has seen, and the same one with other content, and keeps its last
good list. A list that does not verify is refused at launch: a device with an earlier good list keeps that one, and a new
installation blocks every plugin.

When this key is lost or may have leaked, it can be replaced, unlike the Android key: section 7 of
`packages/golpo_plugin_host/doc/trust-and-policy.md` has the steps.

## For the lead: what changes with the key

Nothing in the tests: `make check` is the same with the TEST ONLY key and with the owner's. `app/assets/plugins` holds all four
plugins with either key.

- a test about "the bundled plugins" takes the list from the index (`bundledPluginIds`), never from a list of its own;
- a test that signs a first-party package itself, or that needs a release build to refuse the TEST ONLY key, brings an app
  with that key: `packages/golpo_plugin_host/test/support/test_only_app.dart` and `app/test/support/test_only_app_bundle.dart`;
- a test about the files that the app ships reads those files and holds for either key: the key file parses, the list of
  withdrawn plugins is signed with that key, every plugin installs as first-party, and exactly the plugins that a finished
  app may not have are marked as placeholders.

Write a new test in one of these two ways. A test that signs with the TEST ONLY key and gives the result to the app as it is
shipped works today and fails on the day of the real key.

The commit that brings the key holds the public half, the signed list and the signed plugins **together**: with the key and
without the list `make check` fails, and it should.

Until then `make release-prepare` refuses a release, because the app holds the TEST ONLY key. A run with `DRY_RUN=1` only
says so and goes on.

`tools/bundle-plugins.sh --check` (part of `make check`) looks at both folders. `app/assets/plugins` must be exactly what
`make bundle-plugins` writes: run that after changing a plugin. `app/release_plugins` must be an empty list while the app holds
the TEST ONLY key. With the owner's key every package in it must be signed with that key and have the right line in `index.json`;
one that is missing or that the owner signed before its sources changed is named in the NOTICE line. With `RELEASE=1` the check
accepts only signed packages that equal the sources; that is what `make release-prepare` asks.

While the app holds the TEST ONLY key, the development list is signed with
`fvm dart run tools/plugin-fixtures/bin/sign_revocation_list.dart --list <file> --test-first-party-key --out <file>`.
