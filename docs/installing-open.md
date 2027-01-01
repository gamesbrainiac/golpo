<!-- docs-check -->
# Installing Golpo Open on Android

This guide is for people who want to install the open edition of Golpo on an Android phone or tablet without a store.
You do not need to be a developer. The few commands in it are optional checks. The iPhone part is part 8.

> **Status: there is no release yet.** Nothing is published, so there is nothing to download today. This guide is
> written ahead of the first release. Once it exists, the downloads will be on the releases page,
> <https://github.com/gamesbrainiac/golpo-releases/releases>, and this notice will be removed. Until then, every file
> name, version number and command below is an example of what a release will look like.

## 1. What the open edition is

Golpo comes in two editions. They are built from the same code. What differs is where you get them and how they live on your phone:

| | Store edition | Open edition |
|---|---|---|
| Where it comes from | An app store | A file you download and install yourself |
| App on your phone | Its own app, with its own library | Its own app, with its own library, next to the store edition if you have it |
| App name on your phone | Golpo | Golpo Open |
| Updates | Through the store | Through the app's own update check, or an updater app you choose |

The open edition needs Android 8 or newer. It does not need Google Play services, so it also runs on phones without
them. Casting to Chromecast devices is the one thing that needs them; without them the "Play on" list simply shows the
other outputs.

## 2. Which file to download

Every release has four app files, called APK files. They differ only in the kind of processor they are made for. In the
names below, `1.4.0` stands for the version you are downloading.

| File | Take it when |
|---|---|
| `golpo-open-1.4.0-arm64-v8a.apk` | Your device is a recent phone or tablet. This is most of them. |
| `golpo-open-1.4.0-armeabi-v7a.apk` | Your device is older, with a 32-bit processor. |
| `golpo-open-1.4.0-x86_64.apk` | Your device is an Android emulator or a Chromebook with an Intel or AMD processor. |
| `golpo-open-1.4.0-universal.apk` | You are not sure. It works on every device and is bigger. |

**If you are not sure, take the universal file.** It is the safe choice. If you install the wrong one of the other
three, Android refuses it and nothing is harmed.

A release also has some small files for checking the download (next part): `SHA256SUMS`, `SHA256SUMS.sig`,
`golpo-release.pub` and `provenance.json`. You only need them if you want to check.

## 3. Check your download

Checking is optional, but it is the only way to know that the file is the one we published. There are three checks.
Each is stronger than the one before, and each proves something different. Read what it proves and what it does not.

### The checksum

A checksum is a long number worked out from a file's contents. `SHA256SUMS` lists the right number for every file in
the release. If your copy gives the same number, it arrived whole and unchanged.

Download `SHA256SUMS` into the same folder as your APK file. Then, in that folder:

**macOS.** Open Terminal, go to the folder (for example `cd ~/Downloads`) and type this, using the name of the file you
downloaded:

```sh no-check
grep golpo-open-1.4.0-universal.apk SHA256SUMS | shasum -a 256 -c
```

**Linux.** The same, with the Linux tool:

```sh no-check
grep golpo-open-1.4.0-universal.apk SHA256SUMS | sha256sum -c
```

**Windows.** Open PowerShell in the folder (in File Explorer: File, then Open Windows PowerShell). The first command
works out the number of your file. The second shows the number the list has for it. The two must be the same:

```sh no-check
Get-FileHash .\golpo-open-1.4.0-universal.apk -Algorithm SHA256
Select-String golpo-open-1.4.0-universal.apk SHA256SUMS
```

On macOS and Linux the answer must end in `OK`. On Windows, compare the two long numbers by eye; capital and small
letters do not matter. If you get `FAILED`, or the numbers differ, delete the file and download it again. Do not
install it.

**What this proves:** your file is the same as the one listed in `SHA256SUMS`, so the download was not cut short or
damaged. **What it does not prove:** that the list is ours. Someone who could swap the APK on the download page could
swap the list too, and the check would still say `OK`. The next check closes that gap.

### The signature (optional)

The owner signs `SHA256SUMS` with a private key. Anyone can check that signature with the matching public key. This
needs `ssh-keygen`, which comes with macOS and almost every Linux. On Windows it is part of the OpenSSH tools that
Windows 10 and 11 can install. Download `SHA256SUMS.sig` and `golpo-release.pub` into the same folder.

**First, make sure the public key is the real one.** Do not trust the copy that came with the release alone. Open the
same file in the source code, where it is published separately, and compare:

> `<<PUBLIC KEY NOT PUBLISHED YET. It will be in the file tools/release/golpo-release.pub in the source code,
> https://github.com/gamesbrainiac/golpo/blob/main/tools/release/golpo-release.pub. Compare it with the file that came
> with your download; they must be the same, character for character.>>`

Then, in the folder with the files (here `v1.4.0` is the version you downloaded, with a "v" in front):

```sh no-check
ssh-keygen -Y verify -f golpo-release.pub -I golpo-release -n golpo-open/v1.4.0/SHA256SUMS -s SHA256SUMS.sig < SHA256SUMS
```

The answer must begin with `Good "golpo-open/v1.4.0/SHA256SUMS" signature`. Anything else means: do not install.

**What this proves:** the list was signed by whoever holds the private key that goes with the public key you
compared, and it names this version, so an old list cannot be passed off as a new one. **What it does not prove:** that
the key was never stolen, or that the app is free of mistakes. It only ties the list to the owner's key. It is only as
good as your comparison of the public key.

### The app's signing certificate (optional)

Every Android app is signed with a certificate, and Android uses it to decide whether a new version really comes from
the same maker. The certificate has a fingerprint, a short number that stands for it. The owner publishes the
fingerprint, so you can compare it with the one inside your APK file.

This needs `apksigner`, a tool from Google's Android SDK build-tools (and Java). If you do not already have it, you can
skip this check.

```sh no-check
apksigner verify --print-certs golpo-open-1.4.0-universal.apk
```

Look for the line that says `certificate SHA-256 digest`. Compare it with the published fingerprint. The published one
has colons between pairs; `apksigner` writes it without them. Ignore the colons and the capital letters:

> `<<FINGERPRINT NOT PUBLISHED YET. It will be in the file tools/release/signing-fingerprint.txt in the source code,
> https://github.com/gamesbrainiac/golpo/blob/main/tools/release/signing-fingerprint.txt, and in the notes of every
> release.>>`

**What this proves:** the file is signed with the certificate the owner published, which is the one Android will insist
on for every later update. **What it does not prove:** that the code inside is harmless. And a fingerprint is only
worth anything if you got it from somewhere an attacker could not also change: the source code and the release notes
are two places.

## 4. Allow the install, install, and take the permission away

Android does not let a browser or a file manager install apps unless you allow it, one app at a time. The menus are
called different things on different makers' phones (Samsung, Xiaomi, Pixel and others all word them their own way).
This part uses Android's own names. If yours differ, look in Settings for "Install unknown apps", or search for it.

1. Download the APK file with your browser, or copy it to the phone and find it with a file manager.
2. Tap the file. Android says that this source is not allowed to install apps and offers **Settings**. Tap it.
3. Switch on **Allow from this source** for that one app (your browser or your file manager). This is the setting
   called "Install unknown apps". You can also reach it yourself: Settings, then Apps, then Special app access, then
   **Install unknown apps**, then the app. On Android 8 and 9 it is under Settings, **Apps & notifications**.
4. Go back and tap the file again. Android shows what the app is called, **Golpo Open**. Tap **Install**.
5. When it says the app is installed, tap **Open**, or find **Golpo Open** with your other apps.

**Now take the permission away again.** Go back to the same place (Settings, Apps, Special app access, Install unknown
apps), pick the same app and switch **Allow from this source** off. You only need the permission while installing.
Leaving it on lets anything that app downloads ask to install, which you do not want.

If you later update by tapping Download inside Golpo Open, the file goes to your browser. Android may ask you to allow
installs from that browser again. Allow it for that update, and take it away afterwards in the same way.

## 5. Next to the store edition

You can have both on one phone. They are two separate apps with two separate names, **Golpo** and **Golpo Open**, and
each keeps its own library, bookmarks and settings. Installing the open edition does not replace the store edition,
and the other way round.

To move your library from one to the other, use a backup. In the app that has your library, open Settings, then
**Backup**, and tap **Export library data**. Save the file somewhere you can reach from the other app. In the other
app, open Settings, then Backup, tap **Import library data** and pick the file. A backup holds your library, your place
in each book, your bookmarks and your settings. It does not hold audio files, so downloaded books are not moved.

## 6. Updates

The open edition never updates itself in secret. You choose, in one of two ways.

**In the app.** In Settings, then About, the switch **Check for updates** is on by default. When it is on, the app asks GitHub for
the newest version at most once a day. GitHub can see your device's address. Nothing is
downloaded until you tap **Download**. The download is handed to your browser, and Android asks you to confirm the
install. Tap **Check now** to ask straight away. Turn the switch off, and the app makes no request at all; you then
update by downloading a new file yourself. The app only offers finished versions, never test versions.

**With an updater app.** Updaters such as Obtainium can follow the releases page and tell you about new versions. Give
it the releases page as the source:

```text
https://github.com/gamesbrainiac/golpo-releases
```

An updater must pick exactly one file out of each release. Tell it to filter by name with a pattern, the one for your
file. If you are not sure, use the universal one:

| Your file | Name pattern |
|---|---|
| universal | `^golpo-open-.+-universal\.apk$` |
| arm64-v8a | `^golpo-open-.+-arm64-v8a\.apk$` |
| armeabi-v7a | `^golpo-open-.+-armeabi-v7a\.apk$` |
| x86_64 | `^golpo-open-.+-x86_64\.apk$` |

In Obtainium the pattern goes in the app's settings, in the field for filtering APKs by a regular expression. Leave
test versions (pre-releases) switched off. An updater does not check the signature of `SHA256SUMS`. Android still
refuses an update that is signed with a different certificate than the installed app.

An update installs over the old version and keeps your library, as long as it is signed by the same certificate. It
cannot go back to an older version without removing the app first.

## 7. When something goes wrong

**"App not installed."** Android gives this one message for several causes. Try these in order:

- *The file is damaged.* Check it as in part 3, and download it again if the check fails.
- *Not enough space.* Android needs room for the app and, while it installs, for a second copy. Free up a few hundred
  megabytes in Settings, Storage, and try again.
- *Wrong file for your device.* Your device cannot run a file made for another processor type, or its Android is older
  than 8. Take the universal file (part 2).
- *A conflict with an app already installed.* See the next point.

**A signature conflict.** Android refuses to put an app over another one with the same name that was signed by someone
else, for example a copy somebody built for testing. Android tells you the signatures differ, or says "App not
installed". The only way out is to uninstall the old one first. **That deletes its library.** Export a backup first
(part 5), then uninstall, install, and import the backup. If the old app was the store edition, you do not have this
problem: it is a different app and stays.

**Play Protect shows a warning.** Play Protect is Google's built-in app scanner on phones with Google services. It
may say that the app is from an unknown developer, or offer to scan it, because Golpo Open does not come from the Play
Store. It is a general message for any app installed from outside the store, not a finding about this file. The choice
is yours. Check the download first (part 3), and install only if the checks pass and you are happy to trust it. Do not
switch Play Protect off to get past the message. It also protects your other apps.

**It installs, but the update check says nothing.** The check asks at most once a day, and only while the switch
**Check for updates** is on. Tap **Check now**.

## 8. Golpo Open on an iPhone

> **Status: no iPhone release exists yet, and nothing here has been tried on a real iPhone.** The steps below are
> written from the design of the app and from the official pages of AltStore, SideStore and Apple (read on
> 2026-12-27), not from an install on a phone. Where only a real iPhone can show what happens, this part says so
> with the words "not tried yet". Until the first iPhone release, every address, version number and file name here is
> an example of what it will look like, and this notice will be removed then.

On an iPhone there is no way to install an app from a file the way Android does. Apple allows two ways to put an app
on a phone: the App Store, and signing the app yourself with your own Apple ID. The open edition uses the second way,
through a helper app called **AltStore**. AltStore takes the app file (an IPA file), signs it with your Apple ID and
installs it. Everything in part 1 about the two editions still holds: the open edition is the app called **Golpo
Open** on your Home Screen, with its own library, and it needs iOS 16.1 or newer.

This guide covers AltStore Classic, the version that works with a free Apple ID. AltStore also has a version called
AltStore PAL, which is a different product; this guide does not cover it.

### What you need

- An iPhone with iOS 16.1 or newer.
- An Apple ID. A free one is enough; you do not pay Apple anything.
- AltStore on your iPhone. AltStore Classic is installed from a Mac or Windows computer that runs AltServer, a small
  program from the AltStore makers. Follow their own instructions for that:
  <https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos.md> (Mac) and
  <https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows.md> (Windows). This guide does not repeat
  them. AltStore's page says that on iOS 16 or newer you must also switch on **Developer Mode** (Settings, then
  Privacy and Security, then Developer Mode).

### Add the Golpo source

A source is a list of apps that AltStore reads. Golpo Open has its own, which is also how updates arrive.

1. Open AltStore on your iPhone and go to the **Sources** tab.
2. Tap the **+** button and enter the source address:

   > `<<ALTSTORE SOURCE ADDRESS NOT PUBLISHED YET. It will be in the notes of every release and in the README of the
   > releases repository, https://github.com/gamesbrainiac/golpo-releases. Do not use an address from anywhere
   > else.>>`

3. AltStore shows the source and the apps in it. Golpo Open is the only one.

AltStore's own page describes adding a source this way for AltStore PAL; its Classic pages do not spell out the
steps, so the words on your screen may differ a little. Only add a source you trust: it decides which app AltStore
installs for you.

### Install

1. In the Golpo source, open **Golpo Open** and tap **FREE** (AltStore's name for its install button).
2. AltStore signs the app with your Apple ID and installs it. It uses AltServer on your computer for this, which must be
   reachable (see "Refreshing" below). 
3. Open **Golpo Open** from your Home Screen.

### Trust the developer

Because the app is signed with your own Apple ID, iPhone may refuse to open it the first time. AltStore's install
page says what to do: on the iPhone go to Settings, then General, then **VPN & Device Management**, tap your Apple ID,
tap **Trust**, then **Allow**. The menu is named a little differently in some iOS versions; it is usually near the
bottom of General. You trust yourself here: the name shown is your own Apple ID, not ours. If AltStore reports it
could not open an app, AltStore's error list says the cause can be that you still need to trust your Apple ID here.

### Refreshing: every seven days

This is the part of a free Apple ID that matters most to a listener.

- An app signed with a free Apple ID **expires after seven days.** An expired app can no longer be opened
  (AltStore's page: "Apps installed with AltStore expire after 7 days, at which point they can no longer be opened.").
- AltStore **refreshes** the app, which signs it again for another seven days. It tries to do this in the background
  during the week. For that, your iPhone must be on the same Wi-Fi network as a computer running AltServer, or
  connected to it by USB. Leave AltServer running on the computer (AltStore recommends starting it with the
  computer). If the computer is off or elsewhere for a week, the refresh does not happen.
- You can refresh by hand: open AltStore, go to **My Apps** and tap **Refresh All**.
- **If a refresh is missed**, the app stops opening once the seven days pass. Connect to AltServer and refresh from
  AltStore; the app opens again. Whether your library and your place in each book survive an expired app is **not
  tried yet**. To be safe, export a backup from time to time (part 5).
- The app is meant to work normally until the signature expires. Background playback right after a refresh is **not
  tried yet**.

The app shows the same note in Settings, in the About page.

### What a free Apple ID limits

These are Apple's rules for free accounts, as AltStore and Apple describe them. They are not Golpo's choice.

- **Three apps at a time.** Apple allows up to three apps per device that are installed this way (Apple, on its page
  about memberships, read 2026-12-27). AltStore's page says only three sideloaded apps can be active at a time. If
  you try a fourth, AltStore asks you to deactivate one; it backs the deactivated app's data up and restores it when
  you activate it again. Whether AltStore itself counts as one of the three is not stated there.
- **Ten app ids a week.** An app id is what Apple gives each app, and each app extension too. A free account can
  register ten, and each lasts a week (AltStore's page on app ids; its error 1009 says "You cannot register more than
  10 App IDs within a 7 day period."). If an app needs more than are free, AltStore says you have to wait for ids to
  expire. Golpo Open should need one for the app and one more for its Live Activity extension (next part). 
- **A paid account** removes these limits (SideStore's FAQ says it also extends signing to a year). It is not needed
  for Golpo Open. Apple's page says that free accounts cannot "distribute apps or build more advanced capabilities".

### The lock screen progress of downloads (the Live Activity)

While a download runs, Golpo Open can show its progress on the lock screen and in the Dynamic Island. That small piece
is a separate part of the app, called an extension, and it uses one of the app ids above.

AltStore and SideStore may leave it out when your account has no room for it. The official pages read for this guide do
not say when or how that happens, so what your tool does is **unknown**, and a free account holding the extension is
**not tried yet**. Golpo Open is built to work either way:

- **With** the extension: download progress appears on the lock screen.
- **Without** it: no progress on the lock screen or in the Dynamic Island. Downloads start and finish as usual. You
  still see progress inside the app, and you still get the notifications **Download finished** and **Needs
  attention**. No error appears.

### What is not on the iPhone

The iPhone app asks Apple for no special permission, so a free account is enough to sign it. These things are not in
the iPhone edition, or work differently:

| Feature | On iPhone | Why |
|---|---|---|
| Push notifications (from a server) | None | The app uses no push service. The notifications it has come from the phone itself, like a finished download. |
| Finding devices on your home network | None | The app does not ask for that permission. |
| Chromecast | Not available | Chromecast is not part of the iPhone app. |
| AirPlay | Included, not tried yet | Playing to an AirPlay speaker or TV is Apple's own feature and needs no special permission. |
| CarPlay | **Not available** | The iPhone edition does not include CarPlay, and the source does not list it. |

Playing in the background, the lock screen controls and background downloads are meant to work; they are **not tried
yet** on a real iPhone, including after a refresh. If a feature the app needs is ever refused, the app switches it
off, says so in plain words and does not crash.

### Updating, and taking it away

- **Updating.** New versions arrive through the Golpo source in AltStore, which lists the newest first. AltStore
  shows available updates; its own pages say how to apply them. The open iPhone app makes no update
  request of its own; it says "Updates arrive through the AltStore source". A test version (release candidate) is
  never put into the source.
- **Removing.** Touch and hold **Golpo Open** on the Home Screen and tap **Remove App**. That deletes its library.
  Export a backup first (part 5).
- **Keychain and re-signing:** whether what the app keeps in the iPhone's keychain (such as saved secrets) survives a
  refresh or an update is **not tried yet**.

### SideStore

SideStore is a different tool, a community fork of AltStore. It signs with your Apple ID on the iPhone itself, using a
loopback VPN, and refreshes apps in the background (SideStore's FAQ, https://docs.sidestore.io/docs/faq, read
2026-12-27). That page gives the same free-account limits: three apps (itself included) and ten app ids a week.

The Golpo source is written in AltStore's source format, and SideStore is a fork of AltStore, so **the same source may
work in SideStore. It is not tested and not supported.** If something goes wrong there, we cannot help, and nothing in Golpo
stops it from working.

### If something goes wrong on an iPhone

- **AltStore says you cannot activate more than 3 apps** (error 2009): deactivate one, or remove an app.
- **AltStore says 10 app ids** (error 1009): wait until ids expire, a week after they were made.
- **The app will not open and says the developer is not trusted:** see "Trust the developer".
- **The app stopped opening after a week:** refresh from AltStore (see Refreshing).
- **AltStore will not refresh over Wi-Fi:** plug the iPhone into the computer. AltStore's troubleshooting page also
  says a firewall can block AltServer on Windows.
- **AltStore refuses to install the app:** it checks the app's list of permissions against the file and refuses an app
  that does not match (AltStore's page on making a source). Do not install it from anywhere else.

## How the commands in this guide are tested

For the people who work on Golpo: `make docs-check` runs the commands of this guide on a practice release. The
practice release is made from the release test fixture. It has stand-in app files and a real `SHA256SUMS`, signed with a
throwaway key that exists only while the check runs. The version is a throwaway one, so the names differ from the
examples above, and a test (`tools/release/test/installing-open.test.mjs`) checks that each command of this guide is
the same as the one run here. The commands for Linux and Windows and the `apksigner` command are not run, because they
need other systems and tools.

```sh
dir=$(node tools/release/test/sample-release.mjs)
trap 'rm -rf "$dir"' EXIT
cd "$dir"
grep golpo-open-0.0.1-rc.1-universal.apk SHA256SUMS | shasum -a 256 -c
ssh-keygen -Y verify -f golpo-release.pub -I golpo-release -n golpo-open/v0.0.1-rc.1/SHA256SUMS -s SHA256SUMS.sig < SHA256SUMS
```

And the check must fail on a changed file, so that it cannot say `OK` to everything:

```sh expect-exit=1
dir=$(node tools/release/test/sample-release.mjs)
trap 'rm -rf "$dir"' EXIT
cd "$dir"
echo "one more byte" >> golpo-open-0.0.1-rc.1-universal.apk
grep golpo-open-0.0.1-rc.1-universal.apk SHA256SUMS | shasum -a 256 -c
```
