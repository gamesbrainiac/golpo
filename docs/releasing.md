<!-- docs-check -->
# Releasing Golpo Open

This page is for the owner, who makes a release a few times a year and does not remember the last one. It is made to be
followed from the top. The first parts are the normal path, in order. After that come the special cases: a run that
failed or was cut off, taking a release back, changing a key, losing a key. The rest of the page says how each command
works, for when you want to know why it refused.

A release is built and signed **on the owner's Mac** with a few commands, and published **by the owner**. No hosted
service builds or signs anything. The tasks are in `openspec/changes/add-open-distribution/`.

The guide for the people who install a release is [Installing Golpo Open on Android](installing-open.md).

## What is not ready (2026-12-29)

Read this first. These things do not exist yet, so a real release cannot be made today.

- **No release has been made.** Every command below that publishes has only run against a fake GitHub on a Mac, with
  throwaway keys. None has touched the real releases repository.
- **The keys do not exist.** Not the Android key, not the release signing key, not the plugin key. You make them once, with
  [The release key](#the-release-key-create-it-back-it-up-use-it-task-27). Until `tools/release/signing-fingerprint.txt`
  and `tools/release/golpo-release.pub` are committed, nothing can be signed or checked.
- **The public releases repository and its token do not exist.** You make the repository, its `README.md` and a
  fine-grained token that reaches only that repository ([the token](#the-secrets-of-a-release-task-48-what-there-is-where-it-is-kept-who-reads-it)).
  `tools/release/verify-release.mjs` (task 5.2) does not exist either, so after publishing you check by hand (step 8).
- **A real build needs the Android command-line tools** (`cmdline-tools` with `apkanalyzer`). They are not installed on
  this Mac. The build stops at once without them. Installing them is a change to your Mac, so you are asked first.
- **Three screenshots of the AltStore page are placeholders** (`tools/release/altstore/screenshot-1.png` to `-3.png`). A
  stable release is refused while they are. A pre-release does not use them. See
  [the AltStore pictures](../tools/release/altstore/README.md).
- **The install guide still says "no release yet"**, and shows placeholders for the key and fingerprint
  ([the last part of this page](#before-the-first-release-is-published-the-install-guide)).
- **Nobody has installed a published file yet**, on Android or on an iPhone. What an iPhone needs is in
  [What only a signed install can show](#what-only-a-signed-install-can-show).

The first release is meant to be a **pre-release**, `v0.1.0-rc.1`. A pre-release is public, but no phone is told about it and
the AltStore source does not list it. It needs no pictures. It is the safe way to try the whole path once.

## Checklist for one release

1. Plugins changed since the last release? Sign them and commit (`make sign-first-party`, `make bundle-plugins RELEASE=1`).
2. `make release-notes-draft`, then rewrite the text in plain words.
3. `make release-notes-approve FILE=build/release/notes-draft.md` (you type `approve`).
4. `make release-bump VERSION=1.4.0`, read the diff, commit.
5. Push `main` (your word, agents never push), tag the commit: `git tag v1.4.0`, push the tag.
6. `make release-prepare TAG=v1.4.0` (long; no password). Read the plan. Write down the **plan code**.
7. `make release-publish TAG=v1.4.0 KEYSTORE=... SIGNING_KEY=...` (you type the plan code, the tag, the token and two passwords).
8. Look for `PASS: v1.4.0 is public`. Check the files as a stranger.
9. Eject the stick, close the Terminal window.

Something stopped? Go to [When a run stops](#when-a-run-stops). A bad release? [Take it back](#taking-a-release-back).

## The normal path

Open the Terminal app yourself (not an agent's terminal) in the Golpo folder. Do each step in order. A step says what
to type, what it asks and what you see when it worked. If you see something else, stop and read
[When a run stops](#when-a-run-stops).

**1. Sign the plugins, if one changed.** `make check` names a changed first-party plugin in a line with `NOTICE`.
`make release-prepare` refuses until it is done. How: [The plugins inside the app](#the-plugins-inside-the-app-a-third-key).
You see nothing special. Commit `app/release_plugins`, `app/store_plugins` and `app/assets/plugins`. Skip this step when nothing changed.

**2. Draft the notes.** This reads the commit messages since the last stable tag.

```sh no-check
make release-notes-draft
```
```text
wrote …/build/release/notes-draft.md
  since …: N breaking, N new, N fixed, N other, N left out
  it is a DRAFT, NOT APPROVED: the lead rewrites it, the owner reads it and approves it (make release-notes-approve)
```

It asks nothing. It refuses to overwrite a file that is there (`FORCE=1` does, `OUT=<file>` writes elsewhere). Rewrite
the text in plain language and delete the words `DRAFT, NOT APPROVED`. More: [the change list](#the-change-list-of-a-release-task-43-drafted-by-a-command-approved-by-the-owner).

**3. Approve the notes.** Only you, at a terminal.

```sh no-check
make release-notes-approve FILE=build/release/notes-draft.md
```
```text
This is the text that will be published. Type "approve" to approve it, anything else cancels:
approved …notes-draft.md (if it is edited again, it must be approved again)
```

It prints the whole text first. Any change to the file afterwards, even one character, undoes the approval.

**4. Bump the version.** The version has no `v` here.

```sh no-check
make release-bump VERSION=1.4.0
```
```text
release-bump: app/pubspec.yaml is now 1.4.0+1040099 and CHANGELOG.md starts with "## 1.4.0". Nothing is committed: …
```

For a release candidate: `VERSION=0.1.0-rc.1`. It asks nothing. It stops and changes nothing when the notes are not
approved or changed, when the version has the wrong shape, or when the changelog has that version already. Read the
change (`git diff`), then commit it.

**5. Push and tag.** `make release-prepare` wants the tag to be the commit you have checked out, and that commit to be
in `origin/main`. So the commit must be pushed to `main` first. Pushing is your decision: no agent does it. Then:

```sh no-check
git tag v1.4.0
```

Push the tag too, so that anybody can read `golpo-release.pub` at that tag (the check in
[Checking a release as a stranger](#checking-a-release-as-a-stranger) does). No command of this repository pushes a tag.

**6. Prepare.** It reads no secret and publishes nothing. It takes long (the full tests, then a build of about 16 minutes and
about 40 GB of free disk), so start it and leave the window.

```sh no-check
make release-prepare TAG=v1.4.0
```
```text
release-prepare v1.4.0
step 1/4 notes: …
step 2/4 verify: …
step 3/4 build: …
step 4/4 plan: …
PLAN for v1.4.0
…
plan code      xxxx-xxxx-xxxx-xxxx-xxxx
…
release-prepare: every step passed.
```

It asks nothing. The four steps are `notes` (the approved notes, checked first so that a draft costs a second),
`verify` (tag, version, plugin key, plugins, no APK on the code repository, the tests), `build` and `plan`
([how each works](#bump-and-verify-tasks-45-and-416-make-release-bump-and-make-release-prepare)). Then **read the plan**:
the notes, the asset names, the AltStore entry. **Write down the plan code.** It is kept nowhere. If anything is wrong,
publish nothing: fix it and run `make release-prepare` again, which gives a new code.

The hashes in the plan are those of files that are not signed yet. Never compare them with the published ones.

**7. Publish.** Only you, only after reading the plan. Do [the key steps](#the-release-key-create-it-back-it-up-use-it-task-27)
first: the keys are on the Mac, in `$KEYS` (step 2 of that part).

```sh no-check
make release-publish TAG=v1.4.0 KEYSTORE="$KEYS/golpo-open-release.p12" SIGNING_KEY="$KEYS/golpo-release.key"
```

It prints the release page and says what will be public. It asks, in this order:

1. the **plan code**;
2. the **tag**, typed;
3. the **releases token**, pasted, nothing is shown (it begins with `github_pat_`);
4. the password of the Android key, then the password of the release signing key. The two signing commands ask for these
   themselves. Nothing is shown while you type.

If an earlier release is immutable it also asks you to look at the settings of the releases repository and to type `off`.
When it worked you see:

```text
release-publish: PASS: v1.4.0 is public: https://github.com/…/releases/tag/v1.4.0
  <sha-256>  golpo-open-1.4.0-universal.apk
  … (ten files)
release-publish: the signed files are in …/build/release/1.4.0/public
```

What it refuses and what it does are in [Publishing](#publishing-task-49-make-release-publish).

**8. Check it as a stranger.** Download the files from the releases page into an empty folder and run the commands of
[Checking a release as a stranger](#checking-a-release-as-a-stranger). Both signature lines must say `Good`.

**9. For a stable release, look at the AltStore source** (`altstore/source.json` in the releases repository). It must list
the new version, and the pictures it names must be in `altstore/art/`. A pre-release is not listed.

**10. Finish.** Eject the stick and close the Terminal window (the token and passwords are typed, not stored). At the
first release only, fill in the install guide
([the last part](#before-the-first-release-is-published-the-install-guide)). `tools/release/verify-release.mjs`, which
would check a release for you, is task 5.2 and does not exist yet.

## When a run stops

Every command here stops at the first thing that is wrong and says why in one sentence. Read that sentence. Then find it
below.

### `release-notes`, `release-bump`, `release-prepare` (before the build)

These change nothing outside this folder. Fix what the sentence says and run the command again. The usual ones:

| the sentence says | what to do |
|---|---|
| notes missing, a draft, or changed after approval | step 2 or 3 again (a changed file must be approved again) |
| the tag does not exist / is not the checked-out commit / is not on `origin/main` | tag the commit, check it out, push `main` (step 5) |
| the version does not match the tag | `make release-bump` was not done, or not committed (step 4) |
| the app still holds the TEST ONLY plugin key | the owner's plugin key is not in the app yet: [first-party-key.md](first-party-key.md). A dry run goes on; a real run stops |
| a plugin is not signed or is not what its sources give | step 1 |
| a release of the code repository carries an APK | remove that file from that release: the code repository holds no binary but the [test builds](ci.md#the-releases-page) that GitHub adds by itself, which are not counted |
| could not check that no release carries an APK | there is no network, or no repository is known: give `CODE_REPO=<owner/name>` |
| `make check`, `make flavour-parity`, `make coverage` or `make audit` failed | fix it, then run again from the start |

### The build step

A failed build leaves no result (`No build result of this run is left.`). The build works in `/Users/Shared/golpo-build`.
It **refuses to start when that folder exists**, and never deletes a folder it did not make. Look at the folder. If an
earlier run died, delete it by hand and run again. A tool that is not the pinned version, or a missing
`cmdline-tools`, stops it before anything is built, and names the tool.

### `release-publish` failed or was cut off (ctrl-C, the window closed, the Mac slept)

It takes back what it did and says so in its last lines. Read them.

| it failed | what is left |
|---|---|
| before the draft was published | nothing: the draft and the signed files are deleted |
| after it was published | the release is a draft again, which only you can see. Delete that draft on the releases page, then start again |
| and it could not be taken back | the lines say `LOOK AT` and the address: do what they say at once |
| GitHub did not answer the last commit | the command looks for the commit for up to 6 minutes. When it stays unknown, the release is a draft again and the lines say `LOOK AT`: if the commit is there, AltStore lists a version whose download answers 404, until you publish the draft or revert the commit |
| GitHub did not answer the creation of the draft | the command looks for it for about 3 minutes and deletes it only when it is provably its own. A draft can still appear later: look before you start again |

If the Mac or the window died in the middle, look at the releases page yourself: delete a draft of this version there, and
delete the folders `publishing` and `public` in `build/release/<version>`. Then start again with step 6 (the plan code
changes when the build is made again).

### The number of a version is used up

Once `checksums/<version>/` is in the releases repository, that number is never used again, also not after a
withdrawal. To repair a version, release the next one.

## Taking a release back

Use this when a published version is bad (it loses data, for example). It does not delete anything. Only you run it.

```sh no-check
make release-withdraw TAG=v1.4.0
```

It asks for the **tag**, typed, then for the **releases token**, pasted. It needs no key and no build. You see
`release-withdraw: …` lines and at the end `PASS`. The details, and the order it works in, are in
[Withdrawing](#withdrawing-task-411-make-release-withdraw).

- The app stays on every phone that has it. A phone that read the source minutes ago can still show the version, and its
  download answers 404 until it reads the source again.
- The release becomes a draft; the one before it becomes the latest again. The files and `checksums/<version>/` stay.
- To repair the version, release the next one. Do not publish the draft again.
- When the only release is withdrawn, Golpo Open on Android announces nothing, and the source lists no version. How AltStore
  shows that is **not known**.

**When it fails, or you press ctrl-C**, it takes nothing back. The last lines say what is there now, as far as it could be seen. **Run the same command
again**: it does only what is still missing, and when nothing is missing it changes nothing.

| the lines say | what to do |
|---|---|
| the release is `PUBLIC`, and the source lists the version | nothing is withdrawn yet: run it again |
| the release is `PUBLIC`, and the source does not list the version | only AltStore is done: run it again. If that does not help, edit the release on the releases page and press "Save draft" |
| AltStore `LISTS` the version and its download answers 404 | run it again at once. This happens only when the release was a draft or deleted before the run, or when somebody changed the repository meanwhile |
| `NOT KNOWN` | GitHub did not answer: look at the places that the lines name, then run it again |
| GitHub did not answer, and it `may still` do something | look again after some minutes |
| do it `by hand` | the source is broken, or offers the version at a place that the command cannot change safely. The line gives the two steps in their order |
| the release was renamed, or another release holds files of the version | the command changes only the release of the tag you typed: look at the other one on the releases page |
| the release is `IMMUTABLE` | it cannot become a draft, by nobody. Delete it on the releases page, switch "Immutable releases" off in the settings, and run the command again |
| the latest release is another one than it must be | edit the release that the line names and tick "Set as the latest release". The command changes no other release |

## Changing or losing a key

All of these are in [The release key](#the-release-key-create-it-back-it-up-use-it-task-27). In short:

| what happened | what to do |
|---|---|
| the stick or a file on it is lost or broken | [replace the copy](#when-one-copy-is-lost-or-broken) the same day |
| the yearly check fails | the same |
| you want a new password | [change the password](#change-the-password) (it also replaces the signing key) |
| the signing key is lost or may have leaked | [replace the signing key](#replace-the-signing-key); old signatures stay good |
| the Android key and its password are lost for good | [it cannot be repaired](#when-a-key-or-the-password-is-lost-for-good): a new application id, a new key |
| the Android key's file and the password may both be known | [stop publishing](#when-it-may-have-leaked) and write a notice |
| the releases token leaked or is lost | revoke it on GitHub and make another; it reaches only the releases repository |

## What is left to trust

A release is built and signed on **one machine, by one person**. Nobody else confirms it. The owner decided on
2026-12-23 that no hosted build attestation is made (`tools/release/attest.mjs` does nothing today, and is the place to add one).
This is what somebody who downloads can and cannot check.

**They can check:**

- that the files they downloaded are the files in `SHA256SUMS` (`shasum -a 256 -c`). This finds a damaged or swapped
  download;
- that `SHA256SUMS` and `provenance.json` were signed by the holder of the release signing key, by comparing the key with
  `tools/release/golpo-release.pub` in the source code, at the tag of the release;
- on Android, that an update is signed with the same key as the installed app. Android itself refuses anything else. The
  first install has nothing to compare with except the published fingerprint;
- that the source commit, tag and tool versions are the ones `provenance.json` says (the file is the owner's statement).

**They cannot check:**

- that the APK was really built from the published source. Nothing shows that anybody else can build the same bytes, and
  this guide does not claim it;
- that the owner's Mac was clean when it built and signed. Whoever controlled the unlocked Mac at that moment could read the
  keys ([design D5](../openspec/changes/add-open-distribution/design.md));
- that the signing key was not stolen. A thief of that key alone can make files that pass the signature check, but cannot
  make an update that Android installs over Golpo Open (that takes the Android key) ([details](#when-it-may-have-leaked));
- the iPhone file the way the Android files are checked: the IPA is unsigned on purpose, and AltStore signs it for each
  person with their own Apple ID. Only `SHA256SUMS` and its signature cover it, and the Android key does not;
- that the key line and the fingerprint in the source code are the real ones, if somebody took over the owner's GitHub
  account, because the key, the fingerprint, the releases and the source all live under that account. A person who saved
  the line earlier can notice a change.

## The dry run

A dry run does everything `make release-prepare` does, on a branch with no tag, and publishes, signs and uploads nothing. It
needs approved notes as well (the notes step comes first). The command:

```sh no-check
make release-prepare TAG=v0.1.0-rc.1 DRY_RUN=1 NOTES=<an approved practice file>
```

With `DRY_RUN=1` the tag need not exist and the default branch is not asked. The TEST ONLY plugin key and a "could not
check" of the APK check are reported and passed. An APK found on a release still stops it. It prints no plan code and
its next step says it was a rehearsal. A practice notes file is a normal notes file that you approve like any other
([step 3](#the-normal-path)).

**What was run on 2026-12-29, and what came of it.** The real command was run once, in a throwaway clone of the repository
that lay below the temporary folder of the task agent (so that no tag, no file and no setting of the real repository
changed), with a practice notes file and no network (the checks that need the network were not asked). The slow test steps
of `verify` (`make check`, `make flavour-parity`, `make coverage`, `make audit`) were **not** run in it: `make check` is
run once by the task, and `make audit` asks the network. Result:

```text
step 1/4 notes     passed (approved and unchanged)
step 2/4 verify    the 8 quick checks passed, or were skipped as a dry run skips them (no tag, TEST ONLY plugin key, no repository to ask);
                   the 4 slow test steps were not run here
step 3/4 build     STOPPED: a tool the build needs is missing: the Android cmdline-tools (apkanalyzer) are not installed in the Android SDK …
                   No build result of this run is left.
```

So **the real dry run ends at the build step on this Mac**, before anything is built, and shows no plan. That is the
honest state of the matter: the plan can be seen only once the Android command-line tools are installed (the owner is
asked first). The wording `sdkmanager "cmdline-tools;latest"` in that message needs `sdkmanager`, which is part of the
tools themselves: in Android Studio, SDK Manager, SDK Tools, tick "Android SDK Command-line Tools".

**The plan, on the release test fixture.** To show the plan anyway, `tools/release/test/sample-plan.mjs` runs the same
steps `notes`, `build` and `plan` as a dry run on the fixture of the tests: a throwaway git repository, stand-in stages that
write made-up files instead of building, a practice notes file. `make docs-check` runs it, and checks that the plan lists the
assets and that it says nothing was published, signed, uploaded or tagged:

```sh
plan=$(node tools/release/test/sample-plan.mjs)
grep -q 'PLAN for v1.4.0  (DRY RUN' <<<"$plan"
grep -q '  golpo-open-1.4.0-universal.apk' <<<"$plan"
grep -q '  golpo-open-1.4.0.ipa' <<<"$plan"
grep -q 'release-prepare published, signed, uploaded and tagged nothing, and changed no repository.' <<<"$plan"
grep -q 'release-prepare: every step passed.' <<<"$plan"
```

The plan it recorded (hashes, paths and sizes are the fixture's and mean nothing):

```text
PLAN for v1.4.0  (DRY RUN: it can never be published as it is)
version        1.4.0 (version code 1040099)
built from     commit <40 hex digits> (tag v1.4.0), build run <run id>

ASSETS OF THE RELEASE  (the names they have after signing)
  golpo-open-1.4.0-universal.apk
  golpo-open-1.4.0-arm64-v8a.apk
  golpo-open-1.4.0-armeabi-v7a.apk
  golpo-open-1.4.0-x86_64.apk
  golpo-open-1.4.0.ipa
  SHA256SUMS, SHA256SUMS.sig, provenance.json, provenance.json.sig, golpo-release.pub  (made by `make release-publish`)

HASHES OF THE UNSIGNED BUILD OUTPUTS  (never compare them with the published ones)
CHECKSUM POLICY  (the final SHA256SUMS is made by release-publish after signing)
ALTSTORE SOURCE PREVIEW  (one entry for 1.4.0, valid against the pinned schema; a pre-release adds nothing)

NEXT STEPS (the owner)
  1. A dry run is only a rehearsal. Read this plan, fix what it shows, tag the commit, then run `make release-prepare TAG=<tag>` without DRY_RUN.
release-prepare published, signed, uploaded and tagged nothing, and changed no repository.
```

The first real release (task 5.2) is the real test of everything above.

# How each part works

What follows is reference. Use it when a command refused and you want to know why, or before you change a command.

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
- the plugins inside are exactly the files of the release bundle (`app/release_plugins`), and no plugin that is for development
  only is in the file under any path ([two folders](first-party-key.md#two-folders-one-for-releases-one-for-development));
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

For the owner. You do steps 1 to 20 **once**, in about 40 minutes, and the yearly check in five minutes. Nobody else
does them, and no agent.

**Why it matters.** Android accepts an update only when it is signed with the same key as the installed app. Whoever has
the key and its password can make updates of Golpo Open; when nobody has them any more, nobody can, and nothing brings
the key back. So there are two copies of the key file and two of the password, and you *prove* the second copy works.

**There are two keys**, made in the same sitting:

| | the Android key | the signing key (task 4.18) |
|---|---|---|
| file | `golpo-open-release.p12` | `golpo-release.key` |
| signs | the apps | the list of files of a release (`SHA256SUMS`) and the statement where they come from (`provenance.json`) |
| its public half | `tools/release/signing-fingerprint.txt` | `tools/release/golpo-release.pub` |
| when it is lost | **cannot be replaced** | make a new one and say so |

**One password for both.** (The tool for the signing key calls it a passphrase; it is the same thing.) The two files are always
together, on the Mac and on the stick, and two passwords would be on the same two sheets, so a second one would protect
nothing and could be mixed up. It means: if the password leaks, it has leaked for both keys.

**What you need**

- A USB stick that you will use for nothing else. In Disk Utility, erase it and name it `GOLPO-KEYS`.
- Two sheets of paper and a pen.
- The Terminal app, opened by you (not the terminal of an agent), in the Golpo folder, with no uncommitted changes there.
  In its menu turn on Terminal > Secure Keyboard Entry, so that other programs cannot read what you type.

**Choose the password first.** Take six or more words by dice from a printed word list (search for "EFF large wordlist"),
all in small letters with a hyphen between them. Do not invent the words, and use only letters, digits and hyphens. Write
it on both sheets now, with nothing that says what it is for. **Never keep a sheet with the stick, or in the Mac's bag:**
the file is useless without the password, and that protects you when one of them is stolen.

**Practise.** This runs all the commands below with two throwaway keys in a temporary folder and deletes them. It cannot
touch a real key. It ends with `REHEARSAL PASS`; if it does not, do not start: something on this Mac is different from what this
page expects.

```sh
node tools/release/rehearse-key.mjs
```

While you type a password, Terminal shows **nothing**, not even dots. That is normal. **Wait one second after the
question appears**, because what is typed earlier can be shown; then type it and press Return. The grey
text under a command is what you should see; `…` stands for text that differs. **When you see something else, stop and
read "When a step goes wrong" below.** Until step 13 nothing is final: you can throw the keys away and start again.

<!-- runbook:start -->
### Create the keys

1. Check the Java version. It must be 17 or higher (an older one encrypts the key file with weak methods).

   ```sh no-check
   java -version
   ```
   ```text
   version "…"
   ```

2. Name the folder for the keys. It is in your home folder and not on the Desktop or in Documents, which iCloud may copy.
   You see nothing. **Every time you open a new Terminal window, do this step again first.**

   ```sh no-check
   KEYS="$HOME/golpo-keys"
   ```

3. Name the keys. This name is inside every app you publish, everybody can read it, and it can never be
   changed. Letters, digits and spaces only.

   ```sh no-check
   NAME="Golpo Open"
   ```

4. Make the folder, for you alone. You see nothing. If it says `File exists`, **stop**: you may already have a key.

   ```sh no-check
   mkdir -m 700 "$KEYS"
   ```

5. Create the Android key. It asks for the password twice. (RSA with 4096 bits is a strong key that every Android version Golpo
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

7. Create the signing key, with **the same password**. It asks for it twice, then works for a second or two. (ed25519 is the
   modern kind of key that `ssh-keygen`, on every Mac, can check. The file is encrypted before it is written.)

   <!-- rehearsal: types password, password -->
   ```sh no-check
   tools/release/sign-release.sh new-key --key "$KEYS/golpo-release.key" --name "$NAME"
   ```
   ```text
   New passphrase for the release signing key (nothing is shown while you type):
   The same passphrase again:
   sign-release: made …golpo-release.key, encrypted. Its public half is SHA256:…
   ```

8. Look at both. Each line must begin with `-rw-------`.

   ```sh no-check
   ls -l "$KEYS/golpo-open-release.p12" "$KEYS/golpo-release.key"
   ```
   ```text
   -rw-------…golpo-open-release.p12
   -rw-------…golpo-release.key
   ```

### Publish their public halves

The fingerprint is a short public name of the Android key; the signing key has a public line. Neither is secret: they tell
everybody, and the signing steps, which keys are the real ones.

9. Take the public part out of the Android key file. **Type the password from the paper**, not from memory: this proves that what
   you wrote down is right.

   <!-- rehearsal: types password -->
   ```sh no-check
   keytool -exportcert -rfc -keystore "$KEYS/golpo-open-release.p12" -alias golpo-open -file "$KEYS/golpo-open-release.cer"
   ```
   ```text
   Certificate stored in file …golpo-open-release.cer
   ```

10. Write the fingerprint into the project. You see nothing.

    ```sh no-check
    keytool -printcert -file "$KEYS/golpo-open-release.cer" | sed -n 's/^.*SHA256: *//p' > tools/release/signing-fingerprint.txt
    ```

11. Write the public line of the signing key into the project. **Type the password from the paper** again.

    <!-- rehearsal: types password -->
    ```sh no-check
    tools/release/sign-release.sh public-key --key "$KEYS/golpo-release.key" > tools/release/golpo-release.pub
    ```
    ```text
    Passphrase of the release signing key (nothing is shown while you type):
    sign-release: the key opens; its public half is SHA256:…
    ```

12. Look at both: one line of 32 pairs of letters and digits with colons between them, and one line that begins with
    `golpo-release ssh-ed25519`.

    ```sh no-check
    cat tools/release/signing-fingerprint.txt tools/release/golpo-release.pub
    ```
    ```text
    …:…:…:…
    golpo-release ssh-ed25519 …
    ```

13. Commit them, in two commands. From the first release that people install, the Android key is final.

    ```sh no-check
    git add tools/release/signing-fingerprint.txt tools/release/golpo-release.pub
    ```

    ```sh no-check
    git commit -m "chore(release): publish the public halves of the release keys" -- tools/release/signing-fingerprint.txt tools/release/golpo-release.pub
    ```
    ```text
    2 files changed…
    ```

### Make the second copies, and prove them

14. Put the stick in and name it. You see nothing. (Also after opening a new Terminal window.)

    ```sh no-check
    STICK="/Volumes/GOLPO-KEYS"
    ```

15. Copy both key files. You see nothing.

    ```sh no-check
    cp "$KEYS/golpo-open-release.p12" "$KEYS/golpo-release.key" "$STICK/"
    ```

16. Eject the stick in Finder, pull it out, wait for ten seconds and put it in again. Now the next steps really read the
    stick, and not what the Mac remembers of it.

17. Open **the copy** of the Android key, with the password from the **other** sheet of paper.

    <!-- rehearsal: types password -->
    ```sh no-check
    rm -f "$KEYS/check.cer" && keytool -exportcert -rfc -keystore "$STICK/golpo-open-release.p12" -alias golpo-open -file "$KEYS/check.cer"
    ```
    ```text
    Certificate stored in file …check.cer
    ```

18. Compare it with the published fingerprint. Only `SAME KEY` means that the copy is good.

    ```sh no-check
    keytool -printcert -file "$KEYS/check.cer" | sed -n 's/^.*SHA256: *//p' | diff - tools/release/signing-fingerprint.txt && echo "SAME KEY"
    ```
    ```text
    SAME KEY
    ```

19. Open **the copy** of the signing key and compare it with the published line, with the password from that same **other** sheet.
    Only `SAME SIGNING KEY` means that the copy is good.

    <!-- rehearsal: types password -->
    ```sh no-check
    tools/release/sign-release.sh public-key --key "$STICK/golpo-release.key" | diff - tools/release/golpo-release.pub && echo "SAME SIGNING KEY"
    ```
    ```text
    SAME SIGNING KEY
    ```

20. Eject the stick. Keep it in another building than the Mac, so that one fire or burglary cannot take both. Keep one sheet
    of paper at home and the other in a third place. Put "check the Golpo keys" into your calendar for the same day next year.

You are done. `$KEYS` holds the two key files and two small public `.cer` files.

### Every year: check both copies of both keys

A stick can lose its data without a sign. Get it, open Terminal in the Golpo folder, and do steps 2 and 14 first. Then check
the files on the Mac:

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

<!-- rehearsal: types password -->
```sh no-check
tools/release/sign-release.sh public-key --key "$KEYS/golpo-release.key" | diff - tools/release/golpo-release.pub && echo "SAME SIGNING KEY"
```
```text
SAME SIGNING KEY
```

Then the stick: steps 17 to 20. Use the other sheet of paper for it, so that both are read once a year. If one copy fails and
the other is good, replace the bad one **the same day** (next section). Buy a new stick about every five years.

### When one copy is lost or broken

**The stick or a file on it:** take a new stick, name it `GOLPO-KEYS`, and do steps 14 to 20. If a sheet with the password was
with the lost stick, read "When it may have leaked" instead.

**A file on the Mac, or the whole Mac:** do steps 2 and 14, then step 4 if the folder is gone too. Copy both files back, make
them readable by you alone, then do step 8 and the yearly check of the Mac's files.

<!-- rehearsal: the Mac's file is gone -->
```sh no-check
cp "$STICK/golpo-open-release.p12" "$STICK/golpo-release.key" "$KEYS/"
```

```sh no-check
chmod 600 "$KEYS/golpo-open-release.p12" "$KEYS/golpo-release.key"
```

**One sheet of paper:** write a new one from the other sheet. If you think that somebody has it, change the password.

### Change the password

This helps when somebody may know the password but **cannot have the files**. Choose the new one as you chose the first and
write it on two new sheets. For the Android key it asks for the old password, then twice for the new one.

<!-- rehearsal: types password, new password, new password -->
```sh no-check
keytool -storepasswd -keystore "$KEYS/golpo-open-release.p12"
```
```text
Enter keystore password:
New keystore password:
Re-enter new keystore password:
```

The Android key and its fingerprint stay the same. Older copies of its file, for example in Time Machine, still open with
the **old** password. The signing key gets no new password but is **replaced**, which is better: old copies of it become
worthless. Go on with the next section, and destroy the old sheets when it is finished.

### Replace the signing key

Only the signing key can be replaced, **never the Android key**. Do it when the signing key is lost, may have leaked, or its
password changes. The old file is not needed for anything: old signatures are checked with the old public line, which stays
in the history of the project. Delete it (if it is still there; look twice at the name):

```sh no-check
rm "$KEYS/golpo-release.key"
```

Make the new one, with the password that the Android key has now (do step 3 first in a new window):

<!-- rehearsal: types password, password -->
```sh no-check
tools/release/sign-release.sh new-key --key "$KEYS/golpo-release.key" --name "$NAME"
```
```text
sign-release: made …golpo-release.key, encrypted. Its public half is SHA256:…
```

Publish its line in the place of the old one:

<!-- rehearsal: types password -->
```sh no-check
tools/release/sign-release.sh public-key --key "$KEYS/golpo-release.key" > tools/release/golpo-release.pub
```
```text
sign-release: the key opens; its public half is SHA256:…
```

Then do the yearly check of the Mac's files and steps 12 to 20 (step 13 says `1 file changed`, and the copies on the stick
are replaced). Push the commit before the next release, and write a notice on the releases page: since when there is a new
signing key, its `SHA256:…` name, and whether the old one was lost or may have leaked.

### Sign a release with them

After `make release-android-open` (above). It asks for the password; the next sections say what the two commands do and
refuse. The first signs the apps, the second the list of files, when the release folder is complete.

<!-- rehearsal: skip, it needs a finished build; the test release-key-runbook covers it -->
```sh no-check
tools/release/sign-apk.sh v1.4.0 --keystore "$KEYS/golpo-open-release.p12"
```

<!-- rehearsal: skip, it needs a complete release folder; the test release-key-runbook covers it -->
```sh no-check
tools/release/sign-release.sh v1.4.0 --dir build/release/1.4.0/public --key "$KEYS/golpo-release.key"
```
<!-- runbook:end -->

### When a step goes wrong

| What you see | What it means and what to do |
|---|---|
| `They don't match. Try again` | The two passwords were different. Type it again, twice. After `Too many failures` no key was made: do step 5 again. |
| `the two passphrases are different` or `shorter than 16 characters` | It asks again from the start, three times in all. After `no key was made` do step 7 again. |
| Your password is visible in the window | You typed before the question, or too soon after it. Finish the step, then clear the window with Command-K and close it. If somebody could see it, change the password. |
| `keystore password was incorrect` or `the passphrase is wrong` | A typing mistake: do the step again. If it stays wrong in step 9 or 11, what you wrote down is not what you typed: delete the folder `golpo-keys` in Finder and start again at step 2. That is only safe **before the first release**. |
| `alias <golpo-open> already exists` | There is a key in that file already. Nothing was changed. Stop, and do the yearly check: is it your key? |
| `golpo-release.key exists already` | The same for the signing key. If you did step 7 a moment ago, go on with step 8. |
| `Read-only file system`, `Permission denied`, `is not a file` or `No such file or directory` with a path that begins with `/golpo-`, or `the folder / … belongs to another user` | This Terminal window does not know the folder. Do step 2 (and 14 for the stick), then the step again. |
| `--name needs a value` | This Terminal window does not know the name. Do step 3, then the step again. |
| `can be read by others` or `is open to others` | Do the command that the message ends with: `chmod 600` for a file, `chmod 700` for the folder. |
| `tools/release/…: No such file or directory` | Terminal is not in the Golpo folder. Go there, then the step again. |
| `No such file or directory` with `/Volumes/GOLPO-KEYS` | The stick is not in, or has another name. Rename it in Finder. |
| No `SAME KEY` or `SAME SIGNING KEY`, but lines with `<` or `>` | The copy holds **another** key, or could not be read. Do not rely on it. Do step 17 or 19 again; if that is no help, step 15. Never change `signing-fingerprint.txt` or `golpo-release.pub` to make it match. |
| `Unable to locate a Java Runtime` or `keytool: command not found` | Java is missing: install the JDK that the Android build uses. |
| The commit is refused | The secret scan found something. The two public files are never refused, so a wrong file is in the commit. Do not skip the scan. |

### When a key or the password is lost for good

**Only the signing key is lost:** replace it (above). Nothing happens to installed apps. The signatures of old releases stay
good; whoever checks one takes the public line from the source code of that release.

**The Android key is lost** when both copies of its file are gone, **or** both sheets are gone and you do not remember the
password (then the signing key is lost with it). **It cannot be repaired.** Nobody can restore the key or reset the password:
not Google, not GitHub, not an agent. (While you still have one copy of each, it is not lost: see above.) The consequence:

- Installed copies of Golpo Open keep working, but they can never be updated again.
- Android refuses an app with the same id and another key, unless the user uninstalls the old one, which deletes its data.
- So Golpo Open would go on as a **new app with a new application id** (decided in advance, `openspec/config.yaml`), with a
  new key made with this page. Users install it beside the old one and move their library with a backup (Settings), which
  does not hold the audio files, then uninstall the old app.

What to do: publish nothing; write a notice on the releases page that says exactly this; then plan the new application id.
The store edition is not affected: it has another key.

### When it may have leaked

Somebody may have the keys when a **file and the password** may both be known, for example a stolen bag with the stick and
a sheet, or a program on the Mac that read the file and your typing. A leak of the Android key **cannot be undone** either:
Android has no way to cancel a key. That person can make an app that Android installs over Golpo Open as an update, on every
device where the user can be persuaded to install it.

| What may be known | What to do |
|---|---|
| only the password | Change it today (above), which also replaces the signing key. |
| only the files | They are encrypted, and with six words chosen by dice nobody opens them in practice. Changing the password does **not** protect the stolen copies, which keep the old one. Replace the signing key all the same: it costs little. With a weaker password, treat it as both. |
| the password and the signing key's file, but surely not the Android key's | Change the password today, which also replaces the signing key. The Android key is safe. |
| the password and the Android key's file, or you are not sure | Sign and publish nothing more with this key. Write a notice on the releases page: since when, and that people must install only from that page and compare the checksum. The fingerprint does not help them here: a file signed with the stolen key shows the right one. Then go on as for a lost key: a new application id with a new key, and a new signing key. |

Android can hand an app over from an old key to a new one (`apksigner rotate`), but only from Android 9, and it does not
stop somebody who has the old key on devices that have not updated yet. Our scripts do not support it.

**What a thief of the signing key alone can do.** They can put together a folder of files, with any version number and any
content, that passes "Checking a release as a stranger" below. They **cannot** make an update that Android installs over
Golpo Open (that takes the Android key), and they cannot put a file on the releases page or change the published line (that
takes your GitHub account). So they must bring people to another page. The danger there is somebody who does not have Golpo
Open yet, because Android has nothing to compare a first install with, and the iPhone file, which the Android key does not
protect.

**The signatures of old releases** do not become wrong, but after a leak they prove nothing by themselves: the thief can make
the same for other files. Say in the notice that the old line must not be trusted for anything taken from another place than
the releases page. Old releases are not signed again with the new key; the files there are still protected by your account.

### Never

- Never send a key file or the password by chat or e-mail, and never keep them in cloud notes or a cloud folder.
- Never put them in this repository or any other, or on a hosted service. The secret scan refuses both kinds of key file,
  but do not count on it.
- Never give them to an agent, never type the password where an agent can read the terminal, and never ask an agent to do
  these steps "for you". An agent may read this page and the two public files, nothing else.
- Never type the password as part of a command, and never send the output of `keytool` through `|` in a command that asks for
  the password: then what you type becomes visible. (The commands above do it only where `keytool` asks for none.
  `sign-release.sh` turns the display off itself, before it asks.)
- Never photograph the sheets: a phone sends its pictures to a cloud.

## The plugins inside the app: a third key

LibriVox and Open Library are part of the app, and Audnexus is part of the open edition (Project Gutenberg never is), and a release build offers them only when they are signed with
the owner's plugin key. That is another key than the two above, `golpo-first-party.key`, kept in the same folder and on the same
stick with the same password. [The key that signs Golpo's own plugins](first-party-key.md) says how to make it, once. You sign
only before a release, and only when one of these plugins has changed since you last did; `make check` names them in a line with
`NOTICE`, and `make release-prepare` refuses until it is done:

```sh no-check
make sign-first-party KEY="$KEYS/golpo-first-party.key"
make bundle-plugins RELEASE=1
```

Then commit `app/release_plugins`, `app/store_plugins` and `app/assets/plugins`, before the tag. Every release build takes the plugins from
`app/release_plugins`; the commands below refuse to build when that folder is not signed with the key in the app, and check that
the finished file holds exactly its files. **The key does not exist yet**, so a release built today has no plugin inside.

## The secrets of a release (task 4.8): what there is, where it is kept, who reads it

Only the owner creates these, and only the owner has them. **None of them exists yet.** They are kept outside every repository
and on no hosted service: no GitHub secret, no cloud folder, no notes app. This page names no real place, account or value.

| secret | what it can do | where it is kept | when it is lost |
|---|---|---|---|
| the Android key | sign updates of Golpo Open | an encrypted file on the owner's Mac, and an offline backup on a stick in another building | cannot be replaced |
| the release signing key | sign `SHA256SUMS` and `provenance.json` | the same two places | make a new one |
| the first-party plugin key | make a plugin that the app trusts as Golpo's own | the same two places | make a new one; it needs a new version of the app |
| the password of these files (one for all; the Android keystore and the key in it have the same one) | open them | on paper, two sheets in two places, never beside the files | the keys are lost with it |
| the releases token | change releases and files of the public releases repository | encrypted, on the owner's Mac only; no backup | revoke it and make another |

**The scope of the token.** A fine-grained GitHub token with access to **only the releases repository**, the permission
`Contents: read and write` and no other (GitHub adds `Metadata: read-only` itself), and an end date. It must not reach the
repository of the source code: a request there has to be refused. The login of the `gh` command is not a replacement, because
it reaches every repository of the account.

**Who reads them.** Two commands, both run only by the owner: `make release-publish` ([below](#publishing-task-49-make-release-publish))
and `make release-withdraw` ([below](#withdrawing-task-411-make-release-withdraw); the token only). The owner gives each secret at that moment: a key as the
path of its file, a password and the token at a question on the terminal. They have no usual place to look in and no value to
fall back on, and they do not ask a keychain or `gh` for one. The token is taken from no variable, file or argument either.
`release-publish` starts the first two of these commands itself, and the owner can start each alone:

| command | secret | how it gets it |
|---|---|---|
| `tools/release/sign-apk.sh` | the Android key | the file is an argument, the password is typed |
| `tools/release/sign-release.sh` | the release signing key | the same |
| `make sign-first-party` (`tools/release/sign-first-party.sh`) | the first-party plugin key | the same; it is run before the tag, because the signed plugins are part of the tagged source |

`make release-prepare`, every build, every test and everything on GitHub work without any secret.

**Do not `export` a secret** in a Terminal window: every program that you start there afterwards could read it. Give it to the one
command that needs it, and close the window when you are done.

**The check.** `tools/release/secrets-policy.mjs` looks through every script, workflow and document of the project, and
`make check` fails when another file reads a secret, starts a signing command, names the place of a key or holds one. The files that
may, each with its reason, are in the list `ENTRIES` there. A change to that file is shown to the owner before a push
(`CODEOWNERS`). It finds mistakes, not somebody who hides something; what it cannot see is written at its top.

```sh
node tools/release/secrets-policy.mjs
```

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

## The change list of a release (task 4.3): drafted by a command, approved by the owner

This is about finished releases. The short texts of the test builds are another thing: [What's new](ci.md#whats-new).

The list of changes that a release page shows is not generated and published as it comes. Three steps, three people
(owner decision of 2026-12-27):

1. **Draft** (anyone; the lead). `make release-notes-draft` reads the commit messages since the last stable release tag
   (`v1.2.3`; a `-rc` tag does not count; every commit when there is no stable tag yet) and writes
   `build/release/notes-draft.md`: breaking changes, new, fixed and other. A message that does not follow the
   Conventional Commit style goes to "other" and never fails the run. Merge commits, `chore`, `test`, `docs(openspec)` and
   ticket numbers are left out. A breaking change (`type!:` or a `BREAKING CHANGE:` line) is flagged with the bump it needs:
   at least a minor bump while the major version is 0, a major bump after. Commit messages are untrusted text, so every
   line is plain text with control characters removed, at most 200 characters, Markdown escaped, links broken and
   `@mentions` made to mention nobody. The first line of the file says `status=draft` and the heading says
   `DRAFT, NOT APPROVED`. The command will not overwrite a file that exists (`FORCE=1` does, `OUT=<file>` writes elsewhere).
2. **Rewrite** (the lead). Rewrite the text in plain language for a reader of the release page, and delete the
   paragraph and the words `DRAFT, NOT APPROVED` that the draft starts with.
3. **Read and approve** (the owner only, by hand, at a terminal). Read the file, correct it, then:

   ```sh no-check
   make release-notes-approve FILE=build/release/notes-draft.md
   ```

   It prints the whole text and asks you to type `approve`. It refuses when input or output is not a terminal, when
   you type anything else, and while the words `NOT APPROVED` are still in the text. On success the first line becomes
   `status=approved sha256=<hash of everything below that line>`. No script, test route or tool approves; only this
   command does, and a test scans the repository for any other caller.

`make release-notes-check FILE=<file>` is the check that `make release-prepare` makes as its very first step, before it verifies or builds anything (it makes it again at the end, in the plan step, in case the file changed meanwhile). It
refuses a file that is missing (and says to make a draft), a file that is still a draft (and says the owner approves
it by hand) and a file that was changed after approval, by a single character or a status line put back by hand (and
says the owner reads it again and approves it again). The hash is the only seal, and there is no key in it: it shows that
the text changed after the owner approved it, not who changed it. Practice runs (`DRY_RUN=1`, tests) use their own
throwaway notes in a temporary folder and never the real file.

## Bump and verify (tasks 4.5 and 4.16): `make release-bump` and `make release-prepare`

A release is built on the owner's Mac; nothing is built or published by GitHub. Two commands come first, and neither
commits, tags or publishes anything.

`make release-bump VERSION=1.4.0 [NOTES=<approved notes file>]` sets `version: 1.4.0+1040099` in `app/pubspec.yaml` (the
code is computed from the version by the rules of `version.mjs`) and puts the owner-approved notes under a `## 1.4.0`
heading at the top of `CHANGELOG.md` (the file is made when it is missing). The notes default to
`build/release/notes-draft.md`. It stops, and changes nothing, when the notes are a draft or were changed after the
owner approved them, when the version is not `<major>.<minor>.<patch>` or `-rc.<n>` (no leading `v`), or when the
changelog has a heading for the version already. Read the diff, commit it, then tag.

`make release-prepare TAG=v1.4.0 [NOTES=<approved notes file>]` runs its steps in order (`notes`, `verify`, `build`, `plan`) and stops at the first that fails, with one sentence that
names it and ends in "Nothing was built." (after the build step: "No build result of this run is left."). The first step is `notes`: the tag shape,
then the notes file (default `build/release/notes-draft.md`) must be approved by the owner and unchanged
([the change list](#the-change-list-of-a-release-task-43-drafted-by-a-command-approved-by-the-owner)). It comes first so that
a draft costs a second, not the hour of `verify` and the 16 minutes of the build. The second step is `verify`, which checks in this order: the tag shape;
that the tag exists, is the checked-out commit and is on the default branch (`origin/main`); that `app/pubspec.yaml` and
`CHANGELOG.md` agree with the tag; that the app holds the owner's plugin key and not the TEST ONLY one
([how to put it in](first-party-key.md)); that every plugin of the release bundle (`app/release_plugins`) is signed with that key and is what its sources give now
(it names the ones that are not); that no release of the code repository carries an APK, the test builds of [ci.md](ci.md#the-releases-page) not counted (read from the public
GitHub API; `CODE_REPO=<owner/name>` names the repository when `origin` does not); the docker guard; that no deferred
(`@wip`) scenario belongs to a released capability; then `make check`, `make flavour-parity`, `make coverage` and
`make audit`. The test steps run on the developer machine whatever the owner chooses. With no network the APK check says
it could not check and the run stops. `DRY_RUN=1` runs the same steps on a branch with no tag: no tag is needed, the
default branch is not asked, and the TEST ONLY plugin key (with it no plugin can be signed yet) and a "could not check" of the APK check are reported and
passed; an APK that is seen still stops it. The `build` step follows `verify` and the `plan` step ends the run (both below). Publishing is a separate command, [`make release-publish`](#publishing-task-49-make-release-publish).

### The build step of `make release-prepare` (task 4.6)

After `verify` the command builds, on this Mac with the pinned toolchain, the four groups of a release into
`build/release/<version>/` (git-ignored; a run replaces the result of an older one, and a failed run leaves none):

| folder | content |
|---|---|
| `android-store/` | `golpo-store-<version>.aab`, placeholder (debug) signature: Play Console signs it |
| `android-open/` | the four `PLACEHOLDER-DEBUG-SIGNED-golpo-open-<version>-<abi>.apk`, the note and `BUILD-RECORD.json` |
| `ios-store/` | `golpo-store-<version>.xcarchive`, UNSIGNED (`flutter build ipa --flavor store --no-codesign`) |
| `ios-open/` | `golpo-open-<version>.ipa`, UNSIGNED, and `BUILD-RECORD.json` |
| `BUILD-IDENTITY.json` | the builder identity: tag, commit, run id, the versions the tools reported, the hashes of the pin files |

Each finished app file is scanned for development trust (`tools/guardrails/no-dev-trust.mjs`), the store AAB and the store
archive in `build-store.sh`; a finding fails the stage and leaves no file.

It creates no key and no signature, writes neither `signing-fingerprint.txt` nor `golpo-release.pub`, creates no tag
and publishes and uploads nothing. The IPA is a required asset of a release from this step on (`assets.mjs` refuses a
folder without it).

**The neutral folder.** Everything is built from a clean copy of the tagged commit (`git fetch` of the tag, committed
content only; a dry run without a tag copies `HEAD`) in `/Users/Shared/golpo-build`, so that the path of the checkout
and the home folder cannot get into a build. The command creates that folder, writes the marker `.golpo-build-run` (the
id of the run) first, **refuses to run when the folder exists** (it never reuses, empties or deletes a folder that this
run did not create: look at it, delete it by hand, start again) and deletes it afterwards, also after a failed stage or
an interrupt, and only while the marker still holds the run's id. The build needs about 40 GB of free disk.

**The pins.** Before anything is built the tools are read as they report themselves (`toolchain.mjs`): Flutter and Dart
(`fvm flutter --version --machine`), Node, the JDK (the pin is the major version), the Android build-tools folder that
the pin names, and Xcode (no pin; recorded only). A tool that differs stops the run with its name, its version and the
pin. Then the stages run in the copy, one after the other, the first failure ends the run (a broken iOS build stops it
too, and nothing of the earlier stages is kept): `flutter pub get --enforce-lockfile`, `tools/release/build-store.sh aab`,
`build-android-open.sh`, `build-store.sh archive`, `make-ipa.sh`. After them: both build records must say that the source
stayed clean at the tagged commit.

**The proof of no path.** `path-scan.mjs` searches the INSIDE of every artefact: the unzipped APKs, the AAB and the IPA,
archives within archives, the compiled libraries, the dex files and plists, and the file names. It looks for the user
name of this account exactly as the system spells it, as a word (so an application id that holds the name inside a longer word is no hit, and neither is the
name of a person in a licence text), the home folder and the checkout. One hit, or an archive it cannot open, stops the run and removes the result.
`node tools/release/path-scan.mjs --root . build/release/<version>/*` runs the same search by hand.

### The plan step of `make release-prepare` (task 4.7): the run ends with a summary

The last step reads the build result and **prints** a plan; then the command ends. It signs, uploads, tags and publishes nothing, writes no
file, makes no network request and does not touch the releases repository. It checks the notes again first (the file could have changed
during the build) and stops with one sentence, printing no summary, when the notes are not approved, when an asset of the build result is
missing (it names it), when the build result holds a link instead of a file, when `BUILD-IDENTITY.json` is not valid or when the AltStore
source preview would not pass the pinned schema (it gives the validator's reasons).

The summary lists, in this order:

1. the version and version code, the commit and build run of `BUILD-IDENTITY.json`, and the folder of the build result;
2. the approved notes as they will be published, with their hash;
3. the asset names of the release after signing: the four APKs, the IPA, `SHA256SUMS`, `SHA256SUMS.sig`, `provenance.json`, `provenance.json.sig`, `golpo-release.pub`;
4. **the SHA-256 and size of every UNSIGNED build output** (a folder, the store archive, has no single hash). The Android files are
   debug-signed placeholders and the iOS files carry no signature: signing changes the APKs, so these hashes are **never** to be compared
   with the published ones;
5. the checksum policy: the final `SHA256SUMS` is computed by `make release-publish` **after** signing, over the signed assets;
6. the AltStore source entry this release would add, made by `altstore.mjs` on the app's base source (`tools/release/altstore/base.json`;
   the published `source.json` is read only when publishing) and validated against the pinned schema. The date in it is the time of the plan.
   A pre-release is never listed, and the summary says so instead;
7. the owner's next steps: read the plan, then run `make release-publish TAG=<tag>`.

Near the top and again at the end it shows the **plan code**, five groups of four letters and digits. It stands for the tag, the commit, the
build run, the approved notes and the hash of every build output, and `make release-publish` asks for it. When any of these changes, the code
changes. A dry run has no code.

Text that comes from the notes or from file names goes through `plain()` before it is printed: control and non-ASCII characters show as `?`
(the notes themselves are unchanged). **A dry run needs approved notes too** (it performs every step except signing and publishing): with a draft
or without a notes file it stops in the first step, and the owner or the lead makes and approves a practice file first (`NOTES=<file>`). Its summary says
that it is a rehearsal and that the owner tags the commit and runs the command again without `DRY_RUN`; it never tells the owner to publish.

## Publishing (task 4.9): `make release-publish`

Only the owner runs it, in a Terminal window on the owner's Mac, after reading the plan of `make release-prepare`:

```sh no-check
make release-publish TAG=v1.4.0 KEYSTORE="$KEYS/golpo-open-release.p12" SIGNING_KEY="$KEYS/golpo-release.key"
```

`NOTES=<file>` names another approved notes file, as for `release-prepare`; `ALIAS=<name>` names the key in the keystore when it is not the
usual one. **It has never run against GitHub**: it is tested with a fake GitHub on the Mac and throwaway keys.

**What must be there first:** the two keys and their published halves (the sections above), the releases repository, the releases token, and
`gh` signed in with the owner's account. "Immutable releases" must be **off** in the settings of the releases repository, because the
command could not take a release back otherwise. It cannot read that setting. When an earlier release is immutable, it asks you to look and to
type `off`.

**What it asks for**, in this order:

1. the **plan code** of the plan you read;
2. the **tag**, typed, after it showed the release page;
3. the **releases token**, pasted; nothing is shown. Only a fine-grained token (it begins with `github_pat_`) is taken;
4. the password of the keystore, then the password of the release signing key.

**What it refuses before it asks for any secret:** a GitHub account of this Mac that is not the owner's (it reads the name from the settings of
`gh`, never its login); a run without a terminal; a tag that is not the checked-out, clean commit on the default branch; notes that
are not approved; a missing or incomplete build result; a plan code that is not the one of these files; a tag that was not typed.
With the token, and still before the keys, it refuses a token of another account, a releases repository that is private or
archived, a version that was released before (also a withdrawn one), one that is not higher than every version before it, and a
missing `altstore/source.json` when a stable version was released before.

**What it does then:** it signs private copies of the build result, writes the provenance and `SHA256SUMS`, and checks the whole folder. It
makes a draft release, uploads the ten files, downloads each again and compares its hash, and checks that app updaters can work with the
release. It publishes the draft, looks at the release without signing in, and **last** makes one commit in the releases repository:
`checksums/<version>/` and, for a stable release, the new entry in `altstore/source.json` and the pictures that it names in `altstore/art/`
(only those that differ from what is there). A pre-release is never listed there and brings no pictures. A stable release is refused, before
anything secret is read, while a screenshot is still a placeholder: see [tools/release/altstore/README.md](../tools/release/altstore/README.md).
The signed files stay in `build/release/<version>/public`.

**When something fails**, or you press ctrl-C, it takes back what it did and says so in its last lines. What it can leave, and what to do,
is in [When a run stops](#release-publish-failed-or-was-cut-off-ctrl-c-the-window-closed-the-mac-slept).

```sh no-check
cd tools/release && npm test -- publish   # the tests: the refusals, a failure at every step, a whole run on a terminal
```

## Withdrawing (task 4.11): `make release-withdraw`

It takes a published version back, for example because it loses data. Only the owner runs it, in a Terminal window on the owner's Mac:

```sh no-check
make release-withdraw TAG=v1.4.0
```

**It has never run against GitHub**: it is tested with a fake GitHub on the Mac. It asks for the **tag**, typed, and then for the **releases
token**, pasted. It needs no key, no password and no build. Before it asks for the token it refuses the same as `make release-publish`: a GitHub
account of this Mac that is not the owner's, a run without a terminal, a tag that was not typed. With the token it also refuses a version
that was never released.

**What it does**, in this order:

1. one commit in the releases repository that takes the version out of `altstore/source.json`;
2. the release becomes a draft, which only you can see. The release before it becomes the latest one again;
3. it looks at the source, the release, the files without signing in, and what GitHub calls the latest release. It says `PASS` only when all
   of that was seen to be right.

An entry counts as this version when its number is the same in any spelling (`v1.4.0`), or when its download address leads to a file of this
release. All of them are taken out, and nothing else in the file is changed. **Another fault in the file does not stop the withdrawal**: the
command names the fault and leaves it. Repair it before the next release, because `make release-publish` refuses it.

The source comes first because AltStore would otherwise list a version whose download answers 404 whenever the run stops in between.
A phone that read the source some minutes earlier can still show the version, and its download answers 404 until it reads the source again.

**What stays:** the app on every phone that has it, the draft with its files, and `checksums/<version>/`, so `make release-publish` never takes that
number again. To repair a withdrawn version, release the next one. Do not publish the draft again: AltStore would not list it.

When the only release is withdrawn, there is no latest release, Golpo Open on Android announces nothing, and the source lists no version. **It is not
known how AltStore shows an app without a version**; it may show an error until the next release.

**When it fails, or you press ctrl-C**, it takes nothing back. Run the same command again: see the table in [Taking a release back](#taking-a-release-back).

```sh no-check
cd tools/release && npm test -- withdraw   # the tests: the refusals, a run cut off at every request, a repeat, a whole run on a terminal
```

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
4. Checks the finished IPA file, not the build folder (`ipa-check.mjs`, then `tools/guardrails/no-dev-trust.mjs`, then that its
   plugins are exactly those of `app/release_plugins`), and writes the record.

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
`build/release/<version>/` ([The build step](#the-build-step-of-make-release-prepare-task-46)); its format is at the top of `tools/release/provenance.mjs`.
`write` refuses it unless the tag is on that commit, the pin files have those hashes there, and the tools are the pinned ones.

**The key.** An ed25519 key in an encrypted PKCS#8 file, outside every repository, `chmod 600`. It does not exist yet; only
the owner makes it, with the runbook above ([The release key](#the-release-key-create-it-back-it-up-use-it-task-27)), which also
publishes its line in `tools/release/golpo-release.pub`. While that file is missing, nothing can be signed or verified. Every
release carries a copy of it.

`sign-release.sh new-key` makes the file. It asks for the passphrase twice; refuses one shorter than 16 characters, a file that
exists, a folder that is open to others and one inside a git working tree; makes and encrypts the key in memory (scrypt, 16 MB
and 16 passes, and AES-256); writes only the encrypted form, with mode 600 from the start; opens it again as a check; and
prints only the public half. After a failure or a signal no file is left. The reason for a command of our own: the `openssl` of
macOS (LibreSSL) has no ed25519, so the other way is OpenSSL 3 from Homebrew with two commands in a pipe, where a wrong
`openssl` on the PATH or a missing option leaves no key, a weakly encrypted one or an open one. The file is a standard one, and
OpenSSL 3 opens it too. A file or a key named `TEST ONLY` never signs.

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

### Checksums and signatures only: the attestation seam (task 4.15)

A release ships SHA-256 checksums (`SHA256SUMS`) and the two signatures above, and nothing more: **no hosted build
attestation is made** (owner decision of 2026-12-23), and nothing asks a host whether it could make one. To keep the
pipeline's shape for later, `tools/release/attest.mjs` exports `attest(assets)`, which returns no records. The publish step
calls it through `attestBeforePublish` in the same file, in this order: checksums and signing are done (`SHA256SUMS`,
`provenance.json` and both `.sig` files are among the assets, or nothing runs), then `attest`, then the draft release is
published. If `attest` throws, nothing is published and the message names the asset (the `asset` property of the error it
throws; without one, every asset is named). **To add a hosted attestation, implement `attest`**: nothing else changes.

`make release-publish` calls `attestBeforePublish`; the function and the order check are tested with a stubbed releases API
(`cd tools/release && npm test -- attestations`).

### Checking a release as a stranger

You need the files of the release, a terminal and `ssh-keygen` (OpenSSH 8.1 or newer: every current macOS has it; on Linux
it is in the package `openssh-client` or `openssh-clients`, which small server and container images leave out). `openssl` is
not used: the one of macOS has no ed25519, and it does not know this signature format.

1. Compare the release's `golpo-release.pub` with `tools/release/golpo-release.pub` in the source code
   (<https://github.com/gamesbrainiac/golpo/blob/main/tools/release/golpo-release.pub>). They must be the same. A key taken
   only from the release proves nothing: whoever could replace the files could replace the key beside them. If they differ,
   look for a notice about a new key on the releases page; a release from before it is compared with the same file at its own
   tag (`blob/v1.4.0/` in the place of `blob/main/`).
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

## Before the first release is published: the install guide

[`installing-open.md`](installing-open.md) says that no release exists and shows placeholders where a value of the owner
belongs. At the first release, the owner replaces these, in the same commit that publishes the key and the fingerprint:

1. The notice "Status: there is no release yet" at the top: remove it, and name the first version.
2. The placeholder `<<PUBLIC KEY NOT PUBLISHED YET ...>>`: put the line of `tools/release/golpo-release.pub` there, or
   just say that the reader compares with that file.
3. The placeholder `<<FINGERPRINT NOT PUBLISHED YET ...>>`: put the fingerprint of `tools/release/signing-fingerprint.txt`
   there, in the form of the release notes (`AB:CD:...`).

4. The placeholder `<<ALTSTORE SOURCE ADDRESS NOT PUBLISHED YET ...>>` in part 8 (iPhone): put the real source address
   there (the one in the release notes and the releases repository README), and remove the status notice at the top of
   part 8 once an iPhone release has been installed on a real iPhone. The phrases "not tried yet" in that part are
   claims that only a real iPhone can settle (the Live Activity extension on a free account, the keychain after
   re-signing, background playback after a refresh, the missed-refresh case): replace each with what was seen.

`tools/release/test/installing-open.test.mjs` fails when the guide shows a key or a fingerprint that looks real, so
update that test's placeholder checks in the same commit. `make docs-check` runs the checksum and signature commands of
the guide on a practice release.
