# Releasing the open edition for Android

Releases are built **on the owner's Mac** with one command and published **by the owner**; there is no hosted build, and
the signing keys belong to the owner alone (an encrypted file on the owner's Mac plus an offline backup). This page says
what is built today. **Planned, not built** is marked as such; the tasks are in `openspec/changes/add-open-distribution/`.

## What exists today: the placeholder build (task 2.3)

```sh no-check
make release-android-open TAG=v1.4.0
make release-android-open TAG=v0.0.1-rc.1                 # a throwaway version, for a try
make release-android-open TAG=v1.4.0 LEDGER=<checksums>   # also refuse a code not above every released one
```

The tag is only the **source of the version**: `tools/release/version.mjs` turns it into the version name (`1.4.0`,
`1.5.0-rc.1`) and the version code (see its header). A missing or malformed tag, or a code the ledger already covers,
stops the command before anything is built. The command never creates, moves or pushes a git tag, and it publishes
nothing.

It builds the open edition four times with the pinned toolchain, natively:

| file (in `build/release/android-open/`) | `--target-platform` | ABIs inside |
|---|---|---|
| `PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-universal.apk` | `android-arm,android-arm64,android-x64` | `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| `PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-arm64-v8a.apk` | `android-arm64` | `arm64-v8a` |
| `PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-armeabi-v7a.apk` | `android-arm` | `armeabi-v7a` |
| `PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-x86_64.apk` | `android-x64` | `x86_64` |

Each is its own `flutter build apk --release --flavor open ... --build-name <name> --build-number <code>`. The command
never uses `--split-per-abi`, which would give each ABI a different version code. All four carry the same application id
(`me.nafiulis.golpo.open`) and the same version code.

**These files are placeholders and must never be published.** The release build type is signed with the Android **debug**
key (`app/android/app/build.gradle.kts`), which every developer machine has. The folder is git-ignored, the file names
start with `PLACEHOLDER-DEBUG-SIGNED-` so they can never match a release asset name, and `README-NOT-PUBLISHABLE.txt`
beside them says the same with the SHA-256 of each file. The command never creates, asks for or stores a release key.
The real signing by the owner (task 2.5) and the asset names, `SHA256SUMS` and release notes (task 2.6) have their own
sections below. **Planned, not built:** the key custody runbook (task 2.7).

`BUILD-RECORD.json` beside them names the source commit, whether the source was clean before and after the build, and the
SHA-256 of each file. The signing step needs it: a build from a source with uncommitted changes can be tried, not signed.

A run empties `build/release/android-open/` first. A refusal, a failed build or a failed check leaves it empty, so an
older APK can never pass for the result of a failed run.

There is no podman path yet: inside the container the command stops with a message, because the container Android build
waits for bootstrap-foundation task 3.11.

### What the command checks in the four files

The checks are the list `CHECKS` in `tools/release/android-open-check.mjs`, run on every file; one problem fails the
command and removes the APKs.

- exactly one universal and one APK per ABI of `SHIPPED_ABIS`;
- application id `me.nafiulis.golpo.open`, label "Golpo Open", not the `.e2e` test copy;
- version name and version code equal in all four and equal to the computed ones;
- the ABIs inside each file: `libapp.so`, `libflutter.so`, `libquickjs.so` (plugin sandbox) and `libsqlite3.so` for each of
  its ABIs, and in a per-ABI file **no `lib/` folder of another ABI at all**. Some packages (`libdartjni.so`,
  `libdatastore_shared_counter.so`) ship their libraries for every ABI whatever `--target-platform` says; a per-ABI file
  holding them would install on a device preferring another ABI and then fail to start. `app/android/app/build.gradle.kts`
  leaves them out when the build has exactly one target platform (the per-ABI builds); the universal APK, the store
  archive and the app bundle (all three platforms) are unaffected;
- minimum SDK 26, not debuggable, zip-aligned, signed with the debug key and nothing else;
- no development trust: the whole of `tools/guardrails/no-dev-trust.mjs` runs on each file (development hosts code path,
  development CA, debug network configuration, debug Flutter kernel);
- the bundled plugins equal the committed ones (`app/assets/plugins`);
- what is looked up by name survived shrinking (next section).

- the Play services dependencies (`tools/android/check-play-services.sh`, task 2.11, run on each file): every Play services
  library of the Gradle file is listed with the feature that needs it in `tools/android/play-services-dependencies.txt`
  (today: Cast), and the manifest requires no Google library and holds no Play services content provider;
- the signing certificate against `tools/release/signing-fingerprint.txt` (next section).

It prints name, size and SHA-256 of each file.

### The certificate fingerprint

The file `tools/release/signing-fingerprint.txt` holds the SHA-256 fingerprint of the release certificate: the first line
that is not blank or a `#` comment, 64 hex digits (colons, spaces and any case allowed). **The owner creates it with the
release key; nothing in this repository creates a key or invents a fingerprint.** The check has two modes:

- `placeholder` (what `make release-android-open` runs; the files are signed with the debug key): while the file is missing
  or empty the result says `PLACEHOLDER: ... not publishable`; with a fingerprint in it, it says the debug key does not
  match. A malformed fingerprint is a problem. `publishable` is never true.
- `release` (`checkAndroidOpen({ mode: 'release' })`, for the signing step, task 2.5, and the assets, task 2.6): a missing or
  empty file is a problem (there is no release without a published fingerprint), every APK must carry exactly that
  certificate, and the debug key is refused. Only then is the result `publishable`.

### Shrinking (R8) in the release build

R8 is **on** in Flutter release builds without any setting of ours (code shrinking, obfuscation and resource shrinking;
`app/build/app/outputs/mapping/openRelease/mapping.txt` is its result), and this project keeps it: nothing here turns it
on or off. What would break are classes found by name at run time, so the command reads each APK's `classes*.dex` and
fails when any of these is gone or renamed:

- every activity, service, receiver and provider of the merged manifest (the audio service and its media button receiver,
  the WorkManager foreground service of the transfers, the download action receiver, the artwork provider);
- `io.flutter.plugins.GeneratedPluginRegistrant` (the engine looks it up by name), the transfer worker
  `me.nafiulis.golpo.downloads.TransferWorker` (WorkManager stores its class name), the Cast options provider (named in a
  manifest `meta-data`) and `MainActivity`;
- every platform channel name of the Kotlin sources (`me.nafiulis.golpo/<name>`);
- the native libraries above, per ABI (QuickJS and SQLite are loaded by Dart FFI, not by Java, so R8 does not touch them).

## Signing (task 2.5): only the owner, on the owner's Mac

```sh no-check
tools/release/sign-apk.sh v1.4.0 --keystore /path/to/the/keystore.p12
```

The script takes the placeholder build of `make release-android-open`, asks for the keystore password (nothing is shown
while typing; three attempts), and writes `golpo-open-<version>-<abi>.apk` to `build/release/android-open-signed/<version>/`.
It publishes nothing; the next section takes that folder. The release key does not exist yet: the owner creates it, and how is the custody runbook
(**planned, not built**, task 2.7). The key must be a **PKCS12** keystore: that file is itself encrypted with the password,
and the key inside must have the same password (`keytool` does this for PKCS12). Wait for the prompt before typing: the
terminal shows what is typed before it.

What it does, in this order: refuse what can be refused without the password (next list); copy the four files into a
private folder, compare them with the build record and run the placeholder check on the copies; ask for the password;
compare the key's certificate with `tools/release/signing-fingerprint.txt`; sign with `apksigner`, which also aligns
(schemes v2 and v3; no v1, which nothing from Android 8 on reads); check that every signed file holds exactly the contents
of its placeholder, carries v2 and v3 of one signer, and passes the check above in `release` mode; only then move the
folder into place. After a failure or a signal no signed file is left.

It refuses:

- a missing, empty, malformed or uncommitted `tools/release/signing-fingerprint.txt`, and a key whose certificate is another;
- the Android debug key, and a keystore, alias or certificate marked `TEST ONLY`;
- a source with uncommitted changes, another commit than the build's, a build without a record or of another version;
- a missing, altered or unsigned placeholder file, and an output folder that exists (it never overwrites signed files);
- a keystore that others can read (`chmod 600` it), that lies inside any git working tree, or that is not PKCS12;
- a password given as an argument.

**Where the key and the password go.** The key is never decrypted to disk: `apksigner` opens the encrypted keystore itself.
(macOS has no tmpfs, and none is needed.) The password goes from the terminal into the memory of the script and through a
pipe to `keytool` and `apksigner`; it is in no argument, no environment variable, no file, no log and no shell history. The
script turns core dumps off, gives those two tools a small environment of their own, never prints their output, and
overwrites its copy of the password when the files are signed. Of the key, only the certificate's fingerprint is printed.

**Where they could still be seen:** in the memory of the script and of the two Java programs for the seconds they run (by
an administrator or a debugger on the same Mac; macOS encrypts swap), by a program that records the keyboard (Terminal's
"Secure Keyboard Entry" helps), on the clipboard when the password is pasted, and by changed copies of this script,
`node`, `java` or `apksigner`. `ps` and the shell history show the path of the keystore and `ps` shows its alias, neither
of which is secret. `--password-stdin` reads the password from standard input, for the tests and a calling script; do not
use it with `echo` by hand, that puts the password into the shell history.

## Asset names, SHA256SUMS and release notes (task 2.6)

`tools/release/assets.mjs` (no dependency; run by the owner on the Mac, nothing here publishes):

```sh no-check
node tools/release/assets.mjs sums  --dir <folder of the four signed APKs> --version 1.4.0   # writes <folder>/SHA256SUMS
node tools/release/assets.mjs check --dir <folder> --version 1.4.0                           # the folder against its SHA256SUMS
node tools/release/assets.mjs notes --version 1.4.0 [--changes <text file, one change per line>] [--out notes.md]
```

- The four names are `golpo-open-<version>-universal.apk`, `-arm64-v8a.apk`, `-armeabi-v7a.apk` and `-x86_64.apk`
  (`assetName`, `apkNames`; `stageAssets` copies four signed files to them).
- `sums` refuses a folder with a missing APK, an unexpected file, a `PLACEHOLDER-DEBUG-SIGNED-` file or
  `README-NOT-PUBLISHABLE.txt`, and unless the release-mode APK check (certificate of
  `tools/release/signing-fingerprint.txt`) says publishable. `SHA256SUMS` lists the four APKs, the IPA, `provenance.json`
  and `golpo-release.pub` when present, never itself or a `.sig`. It is read by `shasum -a 256 -c` and `sha256sum -c`.
- `check` refuses a missing, extra, renamed or changed file, an APK left out of the list, a malformed line and a placeholder.
- `notes` writes plain-English notes (what is new, or "Maintenance release"; which file to take; how to check it; the
  fingerprint in the `AB:CD:...` form; the guide link). It refuses while the fingerprint file is missing, empty or malformed,
  and a change line holding a ticket number or only a commit hash.

## Looking at a placeholder build on a device

Use the **universal** file on the tablet: it runs on every ABI, so there is nothing to choose, and it is the one that
proves the ABI split did not remove anything. Install it by hand. It has the application id of the open edition, so it
replaces the open debug build only when its version code is not lower; otherwise uninstall that one first (this removes
its data). It never touches the store edition. In the release build, look at: playing a book in the background and from
the media notification; a background download that survives leaving the app (the transfer service); installing a plugin
and running a search (QuickJS); the library after a restart (SQLite); Cast discovery without Google Play services dialogs.
A release build has no hot reload and no development host mapping.
