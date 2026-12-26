<!-- docs-check -->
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
sections below, and so has the key itself: [The release key](#the-release-key-create-it-back-it-up-use-it-task-27).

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

## The release key: create it, back it up, use it (task 2.7)

For the owner. You do steps 1 to 17 **once**, in about half an hour, and the yearly check in five minutes. Nobody else
does them, and no agent.

**Why it matters.** Android accepts an update only when it is signed with the same key as the installed app. Whoever has
the key and its password can make updates of Golpo Open; when nobody has them any more, nobody can, and nothing brings
the key back. So there are two copies of the key file and two of the password, and you *prove* the second copy works.

**What you need**

- A USB stick that you will use for nothing else. In Disk Utility, erase it and name it `GOLPO-KEYS`.
- Two sheets of paper and a pen.
- The Terminal app, opened by you (not the terminal of an agent), in the Golpo folder, with no uncommitted changes there.
  In its menu turn on Terminal > Secure Keyboard Entry, so that other programs cannot read what you type.

**Choose the password first.** Take six or more words by dice from a printed word list (search for "EFF large wordlist"),
all in small letters with a hyphen between them. Do not invent the words, and use only letters, digits and hyphens. Write
it on both sheets now, with nothing that says what it is for. **Never keep a sheet with the stick, or in the Mac's bag:**
the file is useless without the password, and that protects you when one of them is stolen.

**Practise.** This runs all the commands below with a throwaway key in a temporary folder and deletes it. It cannot touch
a real key. It ends with `REHEARSAL PASS`; if it does not, do not start: something on this Mac is different from what this
page expects.

```sh
node tools/release/rehearse-key.mjs
```

While you type a password, Terminal shows **nothing**, not even dots. That is normal. **Wait one second after the
question appears**, because what is typed earlier can be shown; then type it and press Return. The grey
text under a command is what you should see; `…` stands for text that differs. **When you see something else, stop and
read "When a step goes wrong" below.** Until step 11 nothing is final: you can throw the key away and start again.

<!-- runbook:start -->
### Create the key

1. Check the Java version. It must be 17 or higher (an older one encrypts the key file with weak methods).

   ```sh no-check
   java -version
   ```
   ```text
   version "…"
   ```

2. Name the folder for the key. It is in your home folder and not on the Desktop or in Documents, which iCloud may copy.
   You see nothing. **Every time you open a new Terminal window, do this step again first.**

   ```sh no-check
   KEYS="$HOME/golpo-keys"
   ```

3. Name the key. This name is inside every app you publish, everybody can read it, and it can never be
   changed. Letters, digits and spaces only.

   ```sh no-check
   NAME="Golpo Open"
   ```

4. Make the folder, for you alone. You see nothing. If it says `File exists`, **stop**: you may already have a key.

   ```sh no-check
   mkdir -m 700 "$KEYS"
   ```

5. Create the key. It asks for the password twice. (RSA with 4096 bits is a strong key that every Android version Golpo
   supports can check; 10000 days, 27 years, is the validity Android's own guide uses, because an app cannot change its key
   when it runs out; PKCS12 is a file encrypted with your password, and the key inside has the same password.)

   <!-- rehearsal: types password, password -->
   ```sh no-check
   keytool -genkeypair -storetype PKCS12 -keystore "$KEYS/golpo-open-release.p12" -alias golpo-open -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=$NAME"
   ```
   ```text
   Enter keystore password:
   Re-enter new password:
   Generating … RSA key pair …
   ```

6. Make the file readable by you alone. You see nothing.

   ```sh no-check
   chmod 600 "$KEYS/golpo-open-release.p12"
   ```

7. Look at it. The line must begin with `-rw-------`.

   ```sh no-check
   ls -l "$KEYS/golpo-open-release.p12"
   ```
   ```text
   -rw-------…golpo-open-release.p12
   ```

### Publish its fingerprint

The fingerprint is a short public name of the key. It is not secret; it tells everybody, and the signing step, which key
is the real one.

8. Take the public part out of the key file. **Type the password from the paper**, not from memory: this proves that what
   you wrote down is right.

   <!-- rehearsal: types password -->
   ```sh no-check
   keytool -exportcert -rfc -keystore "$KEYS/golpo-open-release.p12" -alias golpo-open -file "$KEYS/golpo-open-release.cer"
   ```
   ```text
   Certificate stored in file …golpo-open-release.cer
   ```

9. Write the fingerprint into the project. You see nothing.

   ```sh no-check
   keytool -printcert -file "$KEYS/golpo-open-release.cer" | sed -n 's/^.*SHA256: *//p' > tools/release/signing-fingerprint.txt
   ```

10. Look at it: one line of 32 pairs of letters and digits with colons between them.

    ```sh no-check
    cat tools/release/signing-fingerprint.txt
    ```
    ```text
    …:…:…:…
    ```

11. Commit it, in two commands. From the first release that people install, this key is final.

    ```sh no-check
    git add tools/release/signing-fingerprint.txt
    ```

    ```sh no-check
    git commit -m "chore(release): publish the fingerprint of the release certificate" -- tools/release/signing-fingerprint.txt
    ```
    ```text
    1 file changed…
    ```

### Make the second copy, and prove it

12. Put the stick in and name it. You see nothing. (Also after opening a new Terminal window.)

    ```sh no-check
    STICK="/Volumes/GOLPO-KEYS"
    ```

13. Copy the key file. You see nothing.

    ```sh no-check
    cp "$KEYS/golpo-open-release.p12" "$STICK/golpo-open-release.p12"
    ```

14. Eject the stick in Finder, pull it out, wait for ten seconds and put it in again. Now the next step really reads the
    stick, and not what the Mac remembers of it.

15. Open **the copy**, with the password from the **other** sheet of paper.

    <!-- rehearsal: types password -->
    ```sh no-check
    rm -f "$KEYS/check.cer" && keytool -exportcert -rfc -keystore "$STICK/golpo-open-release.p12" -alias golpo-open -file "$KEYS/check.cer"
    ```
    ```text
    Certificate stored in file …check.cer
    ```

16. Compare it with the published fingerprint. Only `SAME KEY` means that the copy is good.

    ```sh no-check
    keytool -printcert -file "$KEYS/check.cer" | sed -n 's/^.*SHA256: *//p' | diff - tools/release/signing-fingerprint.txt && echo "SAME KEY"
    ```
    ```text
    SAME KEY
    ```

17. Eject the stick. Keep it in another building than the Mac, so that one fire or burglary cannot take both. Keep one sheet
    of paper at home and the other in a third place. Put "check the Golpo key" into your calendar for the same day next year.

You are done. `$KEYS` holds the key file and two small public `.cer` files.

### Every year: check both copies

A stick can lose its data without a sign. Get it, open Terminal in the Golpo folder, and do steps 2 and 12 first. Then check
the file on the Mac:

<!-- rehearsal: types password -->
```sh no-check
rm -f "$KEYS/check.cer" && keytool -exportcert -rfc -keystore "$KEYS/golpo-open-release.p12" -alias golpo-open -file "$KEYS/check.cer"
```
```text
Certificate stored in file …check.cer
```

```sh no-check
keytool -printcert -file "$KEYS/check.cer" | sed -n 's/^.*SHA256: *//p' | diff - tools/release/signing-fingerprint.txt && echo "SAME KEY"
```
```text
SAME KEY
```

Then the stick: steps 15 to 17. Use the other sheet of paper for it, so that both are read once a year. If one copy fails and
the other is good, replace the bad one **the same day** (next section). Buy a new stick about every five years.

### When one copy is lost or broken

**The stick or its file:** take a new stick, name it `GOLPO-KEYS`, and do steps 12 to 17. If a sheet with the password was
with the lost stick, read "When it may have leaked" instead.

**The file on the Mac, or the whole Mac:** do steps 2 and 12, then step 4 if the folder is gone too. Copy the file back,
then do steps 6 and 7 and the yearly check of the Mac's file.

<!-- rehearsal: the Mac's file is gone -->
```sh no-check
cp "$STICK/golpo-open-release.p12" "$KEYS/golpo-open-release.p12"
```

```sh no-check
chmod 600 "$KEYS/golpo-open-release.p12"
```

**One sheet of paper:** write a new one from the other sheet. If you think that somebody has it, change the password.

### Change the password

This helps when somebody may know the password but **cannot have the file**. It asks for the old password, then twice for the
new one.

<!-- rehearsal: types password, new password, new password -->
```sh no-check
keytool -storepasswd -keystore "$KEYS/golpo-open-release.p12"
```
```text
Enter keystore password:
New keystore password:
Re-enter new keystore password:
```

Write the new password on two new sheets, do the yearly check of the Mac's file, then steps 12 to 17 (the copy on the stick
is replaced), and destroy the old sheets. The key and its fingerprint stay the same. Older copies of the file, for example
in Time Machine, still open with the **old** password.

### Sign a release with it

After `make release-android-open` (above). It asks for the password; the next section says what it does and refuses.

<!-- rehearsal: skip, it needs a finished build; the test release-key-runbook covers it -->
```sh no-check
tools/release/sign-apk.sh v1.4.0 --keystore "$KEYS/golpo-open-release.p12"
```
<!-- runbook:end -->

### When a step goes wrong

| What you see | What it means and what to do |
|---|---|
| `They don't match. Try again` | The two passwords were different. Type it again, twice. After `Too many failures` no key was made: do step 5 again. |
| Your password is visible in the window | You typed before the question, or too soon after it. Finish the step, then clear the window with Command-K and close it. If somebody could see it, change the password. |
| `keystore password was incorrect` | A typing mistake: do the step again. If it stays wrong in step 8, what you wrote down is not what you typed: delete the folder `golpo-keys` in Finder and start again at step 2. That is only safe **before the first release**. |
| `alias <golpo-open> already exists` | There is a key in that file already. Nothing was changed. Stop, and do the yearly check: is it your key? |
| `Read-only file system`, `Permission denied` or `No such file or directory` with a path that begins with `/golpo-open-release` | This Terminal window does not know the folder. Do step 2 (and 12 for the stick), then the step again. |
| `No such file or directory` with `/Volumes/GOLPO-KEYS` | The stick is not in, or has another name. Rename it in Finder. |
| No `SAME KEY`, but lines with `<` and `>` | The copy holds **another** key, or could not be read. Do not rely on it. Do step 15 again; if that is no help, step 13. Never change `signing-fingerprint.txt` to make it match. |
| `Unable to locate a Java Runtime` or `keytool: command not found` | Java is missing: install the JDK that the Android build uses. |
| The commit is refused | The secret scan found something. A fingerprint alone is never refused, so a wrong file is in the commit. Do not skip the scan. |

### When the key or the password is lost for good

This means: both key files are gone, **or** both sheets are gone and you do not remember the password. **It cannot be
repaired.** Nobody can restore the key or reset the password: not Google, not GitHub, not an agent. (While you still have
one copy of each, it is not lost: see above.) The consequence:

- Installed copies of Golpo Open keep working, but they can never be updated again.
- Android refuses an app with the same id and another key, unless the user uninstalls the old one, which deletes its data.
- So Golpo Open would go on as a **new app with a new application id** (decided in advance, `openspec/config.yaml`), with a
  new key made with this page. Users install it beside the old one and move their library with a backup (Settings), which
  does not hold the audio files, then uninstall the old app.

What to do: publish nothing; write a notice on the releases page that says exactly this; then plan the new application id.
The store edition is not affected: it has another key.

### When it may have leaked

Somebody may have the key when the **file and the password** may both be known, for example a stolen bag with the stick and
a sheet, or a program on the Mac that read the file and your typing. A leak **cannot be undone** either: Android has no way
to cancel a key. That person can make an app that Android installs over Golpo Open as an update, on every device where the
user can be persuaded to install it.

| What may be known | What to do |
|---|---|
| only the password | Change it today (above). |
| only the file | It is encrypted, and with six words chosen by dice nobody opens it in practice. Changing the password does **not** protect the stolen copy, which keeps the old one. With a weaker password, treat it as both. |
| both, or you are not sure | Sign and publish nothing more with this key. Write a notice on the releases page: since when, and that people must install only from that page and compare the checksum. The fingerprint does not help them here: a file signed with the stolen key shows the right one. Then go on as for a lost key: a new application id with a new key. |

Android can hand an app over from an old key to a new one (`apksigner rotate`), but only from Android 9, and it does not
stop somebody who has the old key on devices that have not updated yet. Our scripts do not support it.

### Never

- Never send the key file or the password by chat or e-mail, and never keep them in cloud notes or a cloud folder.
- Never put them in this repository or any other, or on a hosted service. The secret scan refuses keystore files by name and by
  content, but do not count on it.
- Never give them to an agent, never type the password where an agent can read the terminal, and never ask an agent to do
  these steps "for you". An agent may read this page and the fingerprint, nothing else.
- Never type the password as part of a command, and never send the output of `keytool` through `|` in a command that asks for
  the password: then what you type becomes visible. (The commands above do it only where no password is asked for.)
- Never photograph the sheets: a phone sends its pictures to a cloud.

## Signing (task 2.5): only the owner, on the owner's Mac

```sh no-check
tools/release/sign-apk.sh v1.4.0 --keystore /path/to/the/keystore.p12
```

The script takes the placeholder build of `make release-android-open`, asks for the keystore password (nothing is shown
while typing; three attempts), and writes `golpo-open-<version>-<abi>.apk` to `build/release/android-open-signed/<version>/`.
It publishes nothing; the next section takes that folder. The owner creates the release key with the runbook above. The key must be a **PKCS12** keystore: that file is itself encrypted with the password,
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

## The unsigned IPA for iPhone (task 3.2)

```sh no-check
make release-ios-open TAG=v1.4.0
make release-ios-open TAG=v0.0.1-rc.1                 # a throwaway version, for a try
make release-ios-open TAG=v1.4.0 LEDGER=<checksums>   # also refuse a code not above every released one
```

Same arguments and same way of refusing as `make release-android-open`: the tag is only the source of the version
(`tools/release/version.mjs`), nothing is tagged, pushed or published, and a run empties `build/release/ios-open/` first,
so a refusal, a failed build or a failed check leaves it empty. It needs **a Mac with Xcode** (the iOS device SDK, the
licence accepted); on another host or in the container it stops at once with exit status 2. It needs **no Apple account, no
signing team, no certificate and no keychain**, and it opens no simulator, device or Xcode window.

The result is `build/release/ios-open/golpo-open-<version>.ipa` (the name comes from `ipaName` in
`tools/release/assets.mjs`) and `BUILD-RECORD.json`, in the format of the Android command (source commit, whether the
source was clean from start to end, SHA-256 of the file). The IPA is **unsigned on purpose**: AltStore and SideStore sign it
with the user's own Apple ID on the user's side, so nothing here is a placeholder and nothing needs the owner's key.

What `tools/release/make-ipa.sh` does, in this order:

1. `flutter build ios --release --flavor open --no-codesign` with the open defines, `--build-name <version>` and
   `--build-number <code>` from `version.mjs`, so the build number is the same number as the Android version code.
2. Copies `Runner.app` (the build folder stays as it was) and cleans the copy (`make-ipa.mjs prepare`): `strip -S` on the
   app's and the extension's executable (the linker's debug map holds dozens of paths of this Mac: the build folder, the
   package cache, the source folders), `codesign --remove-signature` on every Mach-O that has any signature but the
   linker's own (the frameworks come ad hoc signed), and deletes every `_CodeSignature` folder. None of this uses an identity.
3. Packs `Payload/Runner.app` into the zip (`ipa-zip.mjs`). **Reproducible**: entries sorted by name, every time fixed to
   1980-01-01 00:00:00, modes 0755 (anything executable) and 0644, no extra fields, symbolic links kept as links. The same
   app folder gives the same bytes; the deflate bytes depend on the zlib of the Node that runs it.
4. Checks the finished IPA file, not the build folder (`ipa-check.mjs`), and writes the record.

### What the command checks in the IPA

- the zip holds only `Payload/Runner.app`, no macOS leftovers (`__MACOSX`, `.DS_Store`), no unsafe paths, no symbolic link
  leaving the app, every time and mode as above;
- the app: bundle id `me.nafiulis.golpo.open` (and so ending in `.open`), display name "Golpo Open", build number equal to the
  version code, minimum iOS 16.1 (`IOS_MIN_VERSION`), `DTPlatformName` `iphoneos`. **The version is not the tag's text for a
  release candidate:** Flutter writes `1.5.0-rc.2` as `1.5.0.2` into `CFBundleShortVersionString` (iOS accepts only dots and
  digits), and the check wants exactly that; a stable `1.4.0` stays `1.4.0` (that case is tested on stand-ins only: the real
  run was an `-rc` one);
- the Live Activity extension: exactly one, `GolpoDownloadsActivity.appex`, id `<app id>.LiveActivity`, the same version, build
  number, minimum iOS and display name, extension point `com.apple.widgetkit-extension`;
- every Mach-O (app, extension, the five frameworks): **arm64 only, built for an iPhone (platform iOS, not the simulator),
  none needing more than the minimum iOS**;
- **nothing signed.** No `_CodeSignature`, no `embedded.mobileprovision` or other profile, no certificate file, no certificate
  name (`Apple Development`, `iPhone Distribution`, ...) in any file. In a Mach-O the check **accepts exactly two states**: no
  signature, or the linker's ad hoc signature (code directory flags ad hoc and linker-signed, no team id, no CMS signature, no
  embedded entitlements). The linker puts that on every arm64 binary it writes, it names no identity, and AltStore and SideStore
  replace it. Anything else is a problem. (The real run ends with no signature at all anywhere, because the frameworks' ones
  were taken off.);
- **not a debug build:** no `kernel_blob.bin`, VM or isolate snapshot, no `*.debug.dylib`, no Dart VM service in
  `NSBonjourServices`;
- **no path of this Mac:** every `/Users/` in every file is reported with the file, the string and what it is.

### Paths of this Mac in the IPA

The raw build holds `/Users/<name>/...` in two places. The linker's debug map in the app and extension binaries (the build
folder under `DerivedData`, `~/.pub-cache`, the Flutter SDK, the source folders): **stripped**, so the finished IPA has none.
The compiled Dart code (`Frameworks/App.framework/App`) holds **one** string that **cannot be stripped**: the script address
`file:///Users/<name>/.../app/.dart_tool/flutter_build/dart_plugin_registrant.dart`, the generated plugin registrant, which the
snapshot names by the path of the build folder (it is not a `package:` address). It is a path with the Mac's user name and the
checkout's path, and the command prints it every run as a `KEPT` line; nothing else is allowed through, and any other hit
fails the check. Patching the string inside the snapshot was not done: it would change a compiled program that nobody can
run here. If that string must go, the way is to build in a folder with a neutral path (for example a checkout under
`/Users/Shared/golpo-build`), which is a decision for the owner.

### What only a signed install can show

No check here installs or runs anything. These stay open until the IPA is signed and installed on an iPhone (tasks 3.9 and
3.12, the owner-run checklists): that AltStore and SideStore accept it (including the app extension being re-signed with
its own app id), that the app starts and plays with the stripped binaries, that the Live Activity extension runs, that the
background audio, lock-screen controls and background downloads work, that the release-candidate version `0.0.1.1` reads
properly in AltStore, and that the entitlements the app needs are granted by a free Apple ID (task 3.8 reads them from the
entitlement files, because an unsigned build embeds none).

## Provenance and signatures (task 4.4): only the owner signs

Two files of a release are signed with the **release signing key**, an ed25519 key of its own (not the Android key):
`SHA256SUMS`, which lists every other file, and `provenance.json`, which says where they came from. In this order:

```sh no-check
node tools/release/provenance.mjs write --dir <release folder> --tag v1.4.0        # provenance.json and golpo-release.pub
node tools/release/assets.mjs sums --dir <release folder> --version 1.4.0          # SHA256SUMS, over those two as well
tools/release/sign-release.sh v1.4.0 --dir <release folder> --key /path/to/the/golpo-release.key   # asks for the passphrase
node tools/release/provenance.mjs verify --dir <release folder> --tag v1.4.0       # the whole folder, no secret needed
```

**`provenance.json`** holds the tag, the commit, the release run, the builder (the versions of the tools and the SHA-256 of
the files that pin them) and the SHA-256 of every asset except itself, `SHA256SUMS` and the signatures. The same input
gives the same bytes, and every value is a version number, a hash, a tag, a run id or a name of a fixed list, so no user
name, host name or path fits in. The builder comes from `BUILD-IDENTITY.json`, which the build step writes to
`build/release/<version>/` (**planned, not built**, task 4.6); its format is at the top of `tools/release/provenance.mjs`.
`write` refuses it unless the tag is on that commit, the pin files have those hashes there, and the tools are the pinned ones.

**The key.** An ed25519 key in an encrypted PKCS#8 file, outside every repository, `chmod 600`. It does not exist yet, and
only the owner makes it. The `openssl` that comes with macOS (LibreSSL) cannot make one; OpenSSL 3 (`brew install openssl`,
then make sure `openssl version` says OpenSSL) can, without the open key ever being on the disk:

```sh no-check
umask 077
openssl genpkey -algorithm ed25519 | openssl pkcs8 -topk8 -v2 aes-256-cbc -scrypt -out /path/to/the/golpo-release.key
tools/release/sign-release.sh public-key --key /path/to/the/golpo-release.key   # prints the line to publish
```

That line is the whole of `tools/release/golpo-release.pub`, which the owner commits. While the file is missing, nothing
can be signed or verified. Every release carries a copy of it.

**`sign-release.sh` refuses, before it asks for the passphrase:** a public key file that is missing, empty, malformed, not
committed or marked `TEST ONLY`; a key file that others can read, that lies in a git working tree, that is not encrypted, of
another format or marked `TEST ONLY`; a folder in which the files, `SHA256SUMS` and `provenance.json` do not agree; another
commit than the tag's, or uncommitted changes; APKs that fail the release check (the published Android certificate); a
signature that is already there; a passphrase given as an argument. After the passphrase it refuses a wrong one (three
attempts) and a key that is not the published one. After a failure or a signal no signature is left.

**Where the key and the passphrase go.** The passphrase goes from the terminal into the memory of the script; no other
program is started after that. The key is opened in that memory and never written; there is no temporary file. The
passphrase is overwritten once the key is open; the open key cannot be overwritten from JavaScript and is gone when the
process ends, a moment later. Both could still be seen where the Android key could (section on signing, above).

### Checking a release as a stranger

You need the files of the release, a terminal and `ssh-keygen` (OpenSSH 8.1 or newer: every current macOS has it; on Linux
it is in the package `openssh-client` or `openssh-clients`, which small server and container images leave out). `openssl` is
not used: the one of macOS has no ed25519, and it does not know this signature format.

1. Compare the release's `golpo-release.pub` with `tools/release/golpo-release.pub` in the source code
   (<https://github.com/gamesbrainiac/golpo/blob/main/tools/release/golpo-release.pub>). They must be the same. A key taken
   only from the release proves nothing: whoever could replace the files could replace the key beside them.
2. In the folder of the downloads, with the version you expect in both commands:

   ```sh no-check
   ssh-keygen -Y verify -f golpo-release.pub -I golpo-release -n golpo-open/v1.4.0/SHA256SUMS -s SHA256SUMS.sig < SHA256SUMS
   ssh-keygen -Y verify -f golpo-release.pub -I golpo-release -n golpo-open/v1.4.0/provenance.json -s provenance.json.sig < provenance.json
   ```

   Each must answer `Good "golpo-open/v1.4.0/..." signature for golpo-release with ED25519 key SHA256:...`.
3. Check your download against the list: `grep golpo-open-1.4.0-universal.apk SHA256SUMS | shasum -a 256 -c` (on Linux
   `sha256sum -c`). It must say `OK`.

The text after `-n` is part of what is signed. So the signature of one file does not pass for the other file, and the files
of an older release do not pass for the version you typed.

What this proves: the holder of the release signing key signed exactly these files as that version. The commit, the run and the
tool versions in `provenance.json` are the owner's statement, made on the owner's Mac; no other party confirms them.

## Looking at a placeholder build on a device

Use the **universal** file on the tablet: it runs on every ABI, so there is nothing to choose, and it is the one that
proves the ABI split did not remove anything. Install it by hand. It has the application id of the open edition, so it
replaces the open debug build only when its version code is not lower; otherwise uninstall that one first (this removes
its data). It never touches the store edition. In the release build, look at: playing a book in the background and from
the media notification; a background download that survives leaving the app (the transfer service); installing a plugin
and running a search (QuickJS); the library after a restart (SQLite); Cast discovery without Google Play services dialogs.
A release build has no hot reload and no development host mapping.
