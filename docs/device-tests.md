<!-- docs-check -->
# Device tests

This page is about the Android tablet first; [the mock-store journey on an Android emulator](#on-an-android-emulator) and
[the same journeys on an iOS simulator](#on-an-ios-simulator) follow.

`make e2e-android` runs Golpo's journeys on a real Android tablet or phone, in a **separate test copy** of the app that
it removes afterwards. Your own Golpo, its library, its settings and its keys are not used and not touched.

```sh no-check
make e2e-android
```

You need the Android SDK (as for `make build-android-store`), one device attached by USB with USB debugging on, and
some network connection on the device. The first run builds the app, which takes some minutes. Then leave the device
alone: "Golpo test" opens and closes by itself, once per journey, also in front of the lock screen.

The output has one line per journey:

```text
PASS playback (21 s)
FAIL estimate (40 s): 00:38 +1 -1: Some tests failed.
```

The exit status is 0 when every journey passed and your Golpo is unchanged, 1 when something failed, 2 when the command
refused to run and 130 after Ctrl-C.

| Setting | Meaning |
|---|---|
| `TARGET=emulator` | the [mock-store journeys on an emulator](#on-an-android-emulator); without it the command refuses an emulator |
| `DEVICE=<serial>` | which device, when several are attached (`adb devices` lists them) |
| `ONLY=playback,estimate` | only these journeys |
| `KEEP=1` | leave the test copy installed, to look at it afterwards |
| `MODE=profile` | a profile build instead of a debug build, for the journeys that measure (`plugin-isolation` and `text-scroll`) |

It runs on your own machine only and refuses to start where `CI` is set. **Never use** `flutter test
integration_test/...`, `flutter drive` or `flutter run` for these files with your device attached: they install under the
build's own application id and uninstall it afterwards, and with your Golpo's id that deletes the library.

## What it touches

- It installs one app, `me.nafiulis.golpo.e2e`, shown as **Golpo test**, with its own empty storage; gives that app the
  notification permission; starts and stops it; and uninstalls it at the end, also after a failure or Ctrl-C.
- It writes logs and pictures to `build/e2e-android/` on the computer, and nowhere else.

While the test copy is installed, "Golpo test" can appear in the share sheet for audio files, and it may show a download
notification of its own. Both go with it.

## What it does not touch

- **Your Golpo** (`me.nafiulis.golpo`, `me.nafiulis.golpo.open`). The command only asks Android which version of each is
  installed and when it was last updated, before and after the run, and fails loudly if that changed.
- **Device settings.** It changes none, so there is none to restore. The test copy keeps its own window lit.
- **Other apps, the notification panel, the screen.** It takes no screenshot of the device. The pictures are drawn by
  the test copy from its own window and cannot show anything else.
- **Real services.** The plugin journeys get made-up answers from a server inside the test copy. No journey uses a
  torrent, a magnet link or a debrid provider.
- **What you are listening to.** The journeys that play sound play it at volume zero and do not ask Android for
  the audio, so another app plays on.

The device's serial number is never printed.

### How that is enforced

1. Gradle makes the test copy only when `tools/e2e-android/build.sh` asks for it, never in release builds, and such a
   build cannot make a store or open APK.
2. The command reads the application id from the built APK itself and refuses anything but the test copy's.
3. It asks the device whether it is an emulator, just before it installs. Without `TARGET=emulator` nothing is installed
   on an emulator, and with it nothing is installed on a tablet or phone.
4. Every `adb` call goes through one function (`tools/e2e-android/adb.mjs`) that knows the few calls the command may
   make, word for word. Anything else is refused before `adb` runs.
5. The test code itself stops if its process is not the test copy.

`make test-tools-e2e` (part of `make check`) proves the refusals and the clean-up against a pretend `adb`.

## On an Android emulator

```sh no-check
make e2e-android TARGET=emulator
make e2e-android-clean TARGET=emulator   # removes a test copy that a killed run left
```

It runs the journey `mock-store` and the six [`mock-store-…` journeys](#reading-mock-store-) with a fault each, and no other: the reference store plugin against the real
[mock store](https://github.com/nafiulis/golpo/tree/main/tools/mock-store), from the link install to the sound. It installs
the same "Golpo test" and removes it, and never touches another app, as on a tablet. Only an emulator that is already
running is used; a tablet that is plugged in as well is passed over.

**Once per emulator**, start it so that it asks this computer for names, change two settings, and switch its Wi-Fi off
and on. The command only reads the settings, and says which one is missing:

```sh no-check
emulator -avd <your-avd> -dns-server 127.0.0.1
adb -s emulator-5554 shell settings put global private_dns_mode off
adb -s emulator-5554 shell settings put global captive_portal_mode 0
adb -s emulator-5554 shell svc wifi disable
adb -s emulator-5554 shell svc wifi enable
```

To restore the defaults later: `settings delete global <name>` for both. While the emulator asks this computer, it finds no
other site.

- **The store is started for the run and stopped at the end**, also after a failure or Ctrl-C, together with its DNS
  responder. macOS lets an ordinary process use ports 443 and 53 on all interfaces only, so both listen there, but they
  drop every connection that does not come from this computer; the emulator's do. A dropped one is a line `refused peer`
  with its address in `store-service.log` or `store-dns.log`, and the command prints it. The store's admin interface gets a
  new random token for each run, which is neither printed nor logged.
- **A store that already runs** is left alone and the command refuses: `make mock-store-emulator-down` stops it. This is
  also the state after the command itself was killed (`kill -9`, or the terminal's process was ended by force): it could not
  clean up, so both services keep running, still for this computer only, and "Golpo test" may still be on the emulator.
  Run `make mock-store-emulator-down` and `make e2e-android-clean TARGET=emulator`.
- **A store that is not healthy stops the run**, before the build and once more before anything is installed: its log is
  printed and no journey runs. The log of every run is `build/e2e-android/store-service.log` (`mock-store.log` beside it is
  the journey's own, and `mock-store.store.log` the store's part of that journey; the others have the same two).
- **This test copy trusts the mock store.** Golpo's own connections use the development CA of `tools/mock-store/pki/` for the
  store's name only, at the emulator's address of this computer. Android's debug network configuration is wider: there the
  whole test copy trusts that CA, the sign-in page's web view included, for every site. The limit is in the CA itself: its
  critical name constraints allow certificates for `golpo.test`, `localhost`, loopback addresses and `10.0.2.2` only, so
  it cannot vouch for a real site. Only a debug build can, so `MODE=profile` is refused, and no other build of
  the test copy does.

Without a device the same journeys run in the gate (`app/test/e2e/mock_store_*_test.dart`), against the real store
on loopback. That does not prove what only Android has: its name lookup, port 443, the web view, the download engine and
the player.

## On an iOS simulator

```sh no-check
make e2e-ios
make e2e-ios ONLY=plugin-journey,playback
```

It runs the same list of journeys on this Mac and needs Xcode with an iOS simulator runtime; it refuses with a sentence
that says what to install when one is missing. No iPhone and no Apple account is involved. The result lines, `ONLY`, `KEEP=1`
and the exit statuses are those of `make e2e-android`; `DEVICE` and `MODE` do not apply. Logs and pictures go to
`build/e2e-ios/`.

- **It makes its own simulator**, named "Golpo test e2e-ios" with two numbers, of the newest iOS and a plain iPhone. It
  starts it without a window, installs "Golpo test" there, runs the journeys, then shuts down and deletes that one
  simulator by its id, also after a failure or Ctrl-C. Your simulators are not used, started, stopped, erased or
  deleted, not even one that is open meanwhile: `tools/e2e-ios/simctl.mjs` refuses every call that names another one.
- **`KEEP=1`** leaves it running to look at (`open -a Simulator`). `make e2e-ios-clean` deletes it, as it does one that a
  killed run left. It leaves the simulator of a run that is still going alone.
- **A journey that cannot run there is printed as `SKIP` with the reason**, and the last line counts them:
  `background-engine` (Android's download engine) and `plugin-isolation` (its sound probe is Android code, and the frames
  of a simulator say nothing about an iPhone). The reasons are in `tools/e2e-android/journeys.mjs`. `ios-link`,
  `ios-linked-playback` and `ios-keyboard` are the other way round: they run here and `make e2e-android` skips them.

A simulator is not an iPhone: its processor, memory, sound and secure storage are the Mac's. It shows that the journeys
work with the iOS side of the app, not how fast or how long they run on a phone.

## The journeys

"Real" means the real thing on the device; the other parts are stand-ins.

| Journey | What it does | Real | Not real |
|---|---|---|---|
| `playback` | import a book, play, next chapter, sleep timer, bookmark, restart, resume | screens on the display, import, tag reading, files, database | the sound and its clock, the file picker |
| `estimate` | the reading position follows an hour of audio, corrections, backup and restore | text conversion, database, files | sound, audio focus and media controls, time (simulated), the display |
| `text-reader-perf` | a 5 MB book and a 100,000 word chapter within loosened budgets | text conversion, files, layout and paint work on this processor | the display; it is a debug build, so the numbers show a stall, not a slow frame |
| `text-scroll` (Android only) | a long text scrolls under the player's glass and under a solid panel, twice each, then a library full of covers under the mini player's glass and under a solid one; the glass may not drop clearly more pictures | frames on the display, the reader, the shelf and its tiles, the blur; run it with `MODE=profile` | the controls on the panel (an empty panel of the same height), the library's database (made-up books and covers) |
| `grouping` | in the library a book is held, moved onto another and let go; Undo; the two are grouped again and a third book is dropped on the folder; a fourth goes to a new folder by "Move to"; the app starts again and everything is where it was left | screens on the display, touch handling with the system's holding time, database | the finger (touches made inside the app); the books are rows without audio files |
| `incoming-files` | the channel for shared files answers | the Android side of the channel | the share itself |
| `ios-link` (iOS only) | a file and a folder are added without a copy, found again after a restart, a rename and a move, and reported missing when deleted | bookmarks, the Swift side, import, tag reading, files, database, screens | the system's file picker (the journey starts right below it) |
| `ios-linked-playback` (iOS only) | a linked file and a linked folder play, also across a change of file and after a rename and a move; a deleted file is reported missing and found again with position, bookmark and chapters; a deleted book leaves the file alone; access is given back each time | the same as `ios-link`, and **sound**: the files are opened and played where they are, at volume zero | the system's file picker, audio focus and media notification, the screen lock, iCloud Drive |
| `ios-keyboard` (iOS only) | in the Search tab the keyboard is left by a tap outside the field, a tap on a result (which opens at that first tap), a drag and "Done"; the tab bar is back each time and leads to the Library | screens, router and touch handling; the system's keyboard, when the simulator shows it (below) | the results of the search; the page a result opens |
| `sign-in-web-view` | a plugin's sign-in page: callback, cookie, wipe | the system web view and its cookie store | the site: a page served inside the test copy |
| `plugin-sandbox` | the bundled plugins are installed, one answers a call | signatures, installer, native sandbox, secure storage (Android Keystore), HTTPS checks | the internet: a made-up answer |
| `plugin-journey` | install a plugin from a file, accept what it asks for, sign in, switch it off and on, find a book of its store, install its next version after approving the new access, remove it | the app's screens, package and signature checks, native sandbox, secure storage, which removal has to empty | the store (made-up answers inside the test copy), the system's file picker, the store's sign-in page |
| `search-download-play` | twice: a free book is found, opened, downloaded and played to the end; then a book for a credit: read its details, sign in, say no and then yes to the confirmation, listen to the first file while the second is on its way, go on listening when the book has moved to the library | the app's screens, native sandbox, the plugin's account and credit calls, the download manager, and **sound**: the downloaded MP3s are decoded and played at volume zero | the internet, the store and its files (made-up answers inside the test copy); the store's sign-in page; the secure storage (kept in memory); the background engine (the app's other engine moves the bytes); audio focus and media notification |
| `download-faults` | six times a book is bought for a credit and one of its files is half way when something breaks: the app is killed (and once more right after the library took the book), the links expire, Wi-Fi gives way to cellular, the disk is full, the sign-in expires, the sign-in expires while the app is not running. Each time the download goes on from the bytes it has and ends with one book and one credit spent | as `search-download-play`, without the sound | the same as `search-download-play`; the faults: the kill is a new start of the app over a copy of its database and files as they were at that moment, and the connection, the free space and the full disk are what the test says they are |
| `background-engine` | the background engine takes a download, retries, reports the failure; a cancelled one is forgotten | WorkManager, foreground service, encrypted request store, name lookup | nothing, but **no bytes arrive** (below) |
| `companion-text` | search "dracula", choose the audiobook, download and link the text, 27 of 27 chapters matched, Read, the text follows the audio, "Listen from this chapter" | the Gutenberg plugin (which only development builds have) with its frozen index, the download manager, EPUB check and conversion, chapter matching, the reader, **sound** at volume zero | the internet and the EPUB (below); the audiobook: 27 silent files of 8 seconds, put into the library without the importer; the background engine; audio focus and media notification |
| `companion-text-faults` | "Dracula" plays, and one thing about its text breaks: the app is killed while the text downloads and again while it is prepared, the converted text is deleted, the plugin is removed in the middle of a download, a damaged file, a cut-short one and a web page arrive in place of a good text. Each time the listener is told, no half file is left, a good text stays linked and the sound goes on | as `companion-text`; the sound is measured ([below](#reading-companion-text-faults)) | as `companion-text`; the audiobook is one silent file with 27 chapters; the kill is a new start of the app over a copy of its database and files as they were at that moment |
| `listening` | on Android first the app as installed: the switch in Settings, Finding your place, is on, Golpo asks its one question under the text, and after "Not now" the switch is off (before Android 13 there is no switch and no question); the position button is there, and a pause asks nobody for anything. Then on both the switch in Settings, Read, then: a recognition that a pause started goes on while the book plays on, a seek ends it; a pause finds the place, the text goes there and the sentence is highlighted for 3 seconds; after a scroll a pause moves nothing and play brings the text back, with no position button; a paragraph the listener marked stays, and the place near it counts as known. After that what the real speech recognition says it can do | screens, conversion and chapter matching of the text, the search, the points, database, **sound** at volume zero: a voice of the Mac | in these steps, speech recognition: a stand-in answers with the words that are said in the asked seconds; before Android 13 the switch, which the journey shows for this part; the importer; the text's file picker |
| `mock-store` (Android emulator only) | the store's plugin is installed by its link past both warnings; sign in, search, spend one credit, download; the book is in the library with its chapters and plays; the store then says 2 credits, 3 before | the store (a service on this computer), link install, name lookup and HTTPS on port 443, the sign-in page in the system web view, purchase and licence, Android's download engine, decryption, secure storage, library, **sound** at volume zero | fingers on the sign-in page (a script fills it in); audio focus and media notification; what the store sells is silence |
| `mock-store-…` (six; Android emulator only) | [the store has a problem](#reading-mock-store-): what the screen says, that no book and no file of one is left, and that a credit is spent once or not at all | as `mock-store`; the faults are the store's own | as `mock-store` |
| `plugin-isolation` | a book plays and the Library scrolls while plugins run away: endless loop, unbounded memory, two floods of host calls, a worker that must be killed | **sound** at volume zero with the player's own count of empty outputs, frames on the display, installer, native sandbox with its normal limits | the wedged worker (a test seam); runs are compared with a control (below) |

**Not covered yet: a background download that completes.** The background engine accepts only HTTPS on port 443 of a
name that the device's own name lookup knows. Nothing on the device may listen on port 443, and the development mock
store's name would need the tablet's Wi-Fi DNS setting changed. Until there is a way that loosens no rule, check it by
hand with [downloads-device-checklist.md](downloads-device-checklist.md).

### Reading `companion-text`

It takes about a minute. In place of `www.gutenberg.org` a server inside the test copy answers, with the redirect that
the real site was seen to give. The EPUB is not a recording: `make-dracula-shortened.mjs` in
`packages/golpo_core/test/fixtures/companion/` writes it with the novel's 27 chapters and headings and made-up text. So
the journey does not show that Project Gutenberg's own file is converted and matched.

`build/e2e-android/companion-text.log` has one line starting with `JOURNEY` for each step that was reached: `search`,
`choose`, `linked`, `matched`, `reading`, `followed`, `browsing`, `listening`, `followed again`. The first one missing is
the step that failed. From `reading` on a line says which audio chapter plays, which chapter the heading of the Text tab
names and which paragraph is labelled "Audio is about here"; `gave up waiting:` says the same for the moment the
journey stopped, and `companion-text-stuck.png` shows it.

### Reading `companion-text-faults`

It takes two to four minutes. `companion-text-faults.log` has these lines starting with `JOURNEY`: `killed`, `killed again`,
`killed end`, `cache deleted`, `cache deleted end`, `plugin removed`, `plugin removed end`, `damaged file`, `cut short file`,
`web page`, `corrupt file end`, `measured sound`. The first one missing is the fault that failed.

A test fails with `the sound while ...` when the sound was interrupted: when the player's position and the clock came more
than 100 ms apart, the output ran empty, the player was told anything (a pause, a seek, a new load) or the app was in any
state but playing. How much that proves depends on the player, and the last test interrupts the sound on purpose to say so:

| Where | The line under the result | It means |
|---|---|---|
| Android | `a pause is seen, a gap is seen` | the position and the count of empty outputs come from the player itself |
| iOS, the host | `a pause is seen, a gap would NOT be seen here` | nothing stopped, moved or reloaded the sound; a stutter would not show |

**The kill is not a real one.** The sound cannot outlive a process, so it is measured until the kill and again after "play"
in the new start. What the system itself does when it kills the app, and Android's own background engine after that, is
checked by hand: start a text download, swipe the app away or force-stop it, open it again; the book must end with one text.

### Reading `search-download-play`

It takes about a minute. The second part writes one line starting with `JOURNEY` to `search-download-play.log` for each step
that was reached: `found`, `details`, `cancelled`, `confirmed`, `listening`, `finished`, `library`. The first one missing is
the step that failed; a line `gave up waiting:` names what did not come, and `search-download-play-failure.png` shows the
screen. Nothing may be spent before `confirmed`, and `library` says how often the store was asked to spend.

### Reading `download-faults`

`download-faults.log` has two lines starting with `JOURNEY` for each fault: `killed`, `expired link`, `no Wi-Fi`,
`full disk`, `signed out`, `signed out while dead`, and the same names with `end`. The first one missing is the fault that failed. It does not
show what Android's own background engine does when the system kills the app: check that by hand with
[downloads-device-checklist.md](downloads-device-checklist.md).

### Reading `ios-link`

`build/e2e-ios/ios-link.log` has one line starting with `LINK` for each step that was reached: `file`, `folder`, `copied`,
`restart`, `moved`, `deleted`. The first one missing is the step that failed. `LINK copied: no` means that Golpo's storage
holds no audio file and that the linked file is the only one with its content in all of the app's folders; it is followed
by both counts.

### Reading `ios-linked-playback`

`build/e2e-ios/ios-linked-playback.log` has one line starting with `LINKED` for each step that was reached: `played`,
`next file`, `moved`, `missing`, `found`, `folder found`, `deleted`, `ended`. The first one missing is the step that failed.
Between them, indented lines say what the player did while the journey waited for a book to start. "Access" is counted by
the Swift side itself (`heldForTest`, debug builds only).

A simulator lets an app read files of the Mac without asking, so it shows that access is begun and given back, not that
iOS refuses a file without it. That needs an iPhone, as do iCloud Drive and playing on with the screen locked.

### Reading `ios-keyboard`

`build/e2e-ios/ios-keyboard.log` has one line starting with `KEYBOARD` for each step that was reached. The first one tells
what the run proves: `shown by iOS: yes` means that the system's own keyboard came and went. A simulator may take the
Mac's keyboard for a hardware one and show none; the line then says `no`, and the journey covers the bottom of the window
itself while a field has the focus: it still shows that the app gives up the focus and brings the tab bar back.

### Reading `listening`

It takes one to two minutes. The Mac's voice "Samantha" reads a made-up story of two chapters
(`packages/golpo_core/test/fixtures/listening/journey.txt`) into `build/e2e-ios/speech/` or `build/e2e-android/speech/`; the sound is made for each run and
never committed. Each chapter begins with 35 seconds of silence, so the estimate is ahead of the narrator and only listening
puts it right.

On Android (`make e2e-android ONLY=listening`) the log is in `build/e2e-android/` and begins with a part of its own, with
the steps `book`, `as installed`, `reading` and `question`, and `left alone` for a pause after which nothing was asked. Then come the steps
below with the stand-in, and the real recogniser at the end. On a computer that is no Mac there is no voice: the files are
silent and the last line is `real recognition: NOT RUN`.

**The microphone permission on Android is given by hand.** The journey never asks for it and the command never grants it.
Every run installs the test copy anew, so without help the last line is
`real recognition: NOT RUN, skipped: permission not granted`. To run the real recognition:

```sh no-check
make e2e-android ONLY=listening SPEECH_DATA=1
```

When the screen has stood still at the end for a moment, open the system settings on the device: Apps, "Golpo test",
Permissions, Microphone, "Allow only while using the app". Then go back to "Golpo test". The journey waits 4 minutes for
both. `SPEECH_DATA=1` also lets it download Android's language data for English, which stays on the device. The line
`speech systems after it:` has `read`, the time until the recogniser had read the silence at the start (`read=520ms`, at most
3000, or `read=no`), `misses`, how many recognitions in a row did not read in time, and `risk` when a safeguard has marked the
device. It comes before a failure too. One miss fails the journey (`notStarted, pipe-not-read`); it is not tried again. "Golpo test" has a mark of its own, which goes with it.

`build/e2e-ios/listening.log` has one line starting with `LISTENING` for each step that was reached: `book`, `switch`,
`reading`, `question`, `cancelled`, `found`, `back`, `asked`, `own mark`. The first one missing is the step that failed; a line `gave up
waiting:` names what did not come, and what stood behind the screen: where the audio is, whether the text follows, and the
place of the estimate. `marker at null` (no paragraph labelled "Audio is about here") with an estimate means that the text did not go to it.

**PASS does not mean that speech was recognised.** The line under the result says that, and nothing else does:

```text
PASS listening (75 s)
  listening: real recognition: NOT RUN, support for "en" is deviceUnsupported: real recognition is not available here
```

`NOT RUN` is a good result in a simulator that has no speech recognition or no language data: the journey loads none and
asks for no permission. When the line says `needsDownload`, only the data is missing (iOS 27.2, 2026-12-27), and

```sh no-check
make e2e-ios ONLY=listening SPEECH_DATA=1
```

**downloads Apple's language data for English** into the temporary simulator, which is deleted afterwards with the data
(unless `KEEP=1`), and then runs the real recognition. It needs the internet and waits for at most five minutes. Data that
does not come is `NOT RUN` with the reason, not a failure. A question for a permission is never asked or answered.

With `SPEECH_DATA=1` a line `speech systems:` comes first. On iOS it says for each of Apple's two systems, by names and numbers only:
whether it is available, the state of the language data (`status`), whether the language is `installed`, the audio `format` or
`none`, how many languages are `reserved` and the `limit`, and how the last `reserve` and `download` ended (`nothing-to-load`
means that the system had no installation to offer; both are missing when nothing was loaded in this run). A language that is
installed without a format has no usable model; the app then does not call it ready. The iPhone 17 simulator with iOS 27.2 is
such a case (2026-12-27): `NOT RUN, the language data ... was loaded ..., but there is no usable model here`. Real recognition is
then a check for an iPhone.

`RAN` is followed by the number of words, the time and the place that was found. When the system
says that it is ready and the recognition fails, hears nothing or finds a wrong place, the journey fails; `FAILED` then
names the cause (names and codes of the system's errors) and the system that was used, such as `DictationTranscriber`. No recognised word
is printed. Cutting the seconds out of the file is part of the real recognition, so with `NOT RUN` it was not tested either.
How well a human narrator is recognised is checked on an iPhone with [this checklist](listening-iphone-checklist.md).

### Reading `plugin-journey`

It takes one to two minutes. `plugin-journey.log` has one line starting with `JOURNEY` for each step that was reached: `asked`,
`installed`, `signed in`, `searched`, `disabled`, `updated`, `searched again`, `removed`. The first one missing is the step
that failed; a line `gave up waiting:` names what did not come, and `plugin-journey-failure.png` shows the screen. After the
removal it looks for the plugin's id in every table of the library, in the app's files and in the secure storage.

The test copy is the open edition, because its plugins are installed at the first start and the journey needs them there. Both editions can install a plugin from a file.

### Reading `mock-store-…`

Each takes up to two minutes and has its own `PASS` or `FAIL` line. Every one begins with a test copy that was never
opened (the command installs it again) and a store with its first credits.

| Journey | The fault | What must be seen |
|---|---|---|
| `mock-store-expired-token` | the sign-in token is refused right after "Confirm" | the token is renewed unseen, nobody is asked to sign in, one credit is spent, the book arrives |
| `mock-store-rate-limit` | "too many requests, wait 10 seconds", to a search and to a purchase | "Try again in 10 seconds" with the button off until then; "Nothing was spent: …"; later it works, for one credit |
| `mock-store-slow` | answers after 3 seconds, then after 20 | "Searching" and then the result; "Nothing was spent: …" and "Mock Store could not be searched", each with "Try again" |
| `mock-store-corrupt-file` | one file arrives damaged | the download is refused with "Retry", nothing is in the library; "Retry" brings the book, the credit is spent once |
| `mock-store-no-credits` | none: the account `empty` | "You have 0 credits" and nothing to tap |
| `mock-store-refused` | the store refuses the credit at the last moment | the store's reason; 3 credits are left |

A journey asks for its fault by name, in a file in its output folder; the command finds it there, tells the store's admin
interface and answers (`tools/e2e-android/store-faults.mjs`). The app never gets the token of that interface. After each
journey, also a failed one, the command clears every fault. `<journey>.log` has one line starting with `JOURNEY` for each
step that was reached, and `gave up waiting; on the screen:` says what stood there instead.

### Reading `plugin-isolation`

It takes six to eight minutes. Its figures are the lines starting with `ISOLATION` in
`build/e2e-android/plugin-isolation.log`: some for the warm-up (a debug app is slower in its first minute), two for the
idle control (the same scene without a runaway), two for a busy core, one for each runaway and, last, the verdict. The
endless loop and the unbounded memory end after two seconds or less, so they are repeated until they have as many frames
as a control.

A runaway fails when it is worse than the worse idle control by more than 100 ms of lost sound, one empty output, 5 in
100 frames dropped, one frame (16.7 ms) at the 90th percentile, or 250 ms without a picture. It also fails, whatever the
control shows, with more than half of the frames dropped, more than 33.4 ms at the 90th percentile or 250 ms without a
picture. The plugin-sandbox spec names no figure for frames; these are the ones of the `text-reader-perf` journey. Two
controls more than 5 in 100 frames apart make the run fail as not comparable.

`busy core` is a plain counting isolate without any plugin. It is printed and not judged: it shows that one busy
processor core costs frames on this device whoever keeps it busy, but its figure is not steady enough to compare with.
In debug builds the plugins that compute (`loop`, `memory`, `hashing`, `wedged worker`) drop 3 to 11 in 100 frames more
than the idle control, so **the verdict may be a failure there**; that is known and not decided (task 2.20).

Nobody uses a debug build. For figures close to a release run

```sh no-check
MODE=profile ONLY=plugin-isolation make e2e-android
```

On the Android tablet the verdict was `no problem` in all five runs of 2026-12-28, and no runaway cost sound. Frames dropped:
6.9 to 10.9 % in the idle controls, 8.0 to 9.2 % under `hashing`, 9.8 to 10.7 % with the wedged worker, 6.5 to 9.5 % in the
other phases. `hashing` took 14.4 to 16.3 % until its input stayed out of the heap that all isolates share; a run back at such
figures means that something fills that heap again.

A profile build has the app's code compiled and without its debug checks. What differs from a release: the package stays
debuggable, because the command reads its files with `run-as`, so Android itself runs the player's Java code less
optimised. The journey saves no pictures there, because the framework hands out the drawn layers in debug builds only.

| The verdict says | It means |
|---|---|
| `no problem` | no runaway cost sound or frames beyond that, and the measuring was seen to work on this device |
| `<runaway>: audio gap`, `dropped frames`, `slow frames` or `frozen screen` | an isolation fault, if a second run says the same |
| `not comparable: ...` | the device was busy or hot, or not warm yet: run it again |
| `the measuring did not see the blocked UI` or `... player` | the run proves nothing: the journey blocks each on purpose at the end, and that must show |

A failure with no verdict line is about the plugin (the wrong error, a worker still running) or about
the probe (`PlatformException(probe, ...)`: just_audio or its player changed, see `E2eAudioProbe.kt`).

It cannot show that sound left the speaker, a click too short to empty the output (under about 100 ms), or a slow frame
of a release build.

## Summaries with a real server

Done by hand, because no journey may depend on an AI server.

**2026-12-31, Android tablet (Android 16), Golpo Open at `f0a1d1bd`, Gemma 4 26B on Ollama in the home network, plain `http`
with an IP address.** The book is one long file with a linked text, and the part heard has 5 chapters.

- Worked: the consent question, the story so far (125 s for everything, while the computer was busy with other work), a question
  about a person, about a place and about a name that does not occur, stopping a request, a server that is off, and reading
  stored summaries after a restart.
- Not tried: iPhone, a refused permission, a `.local` name, a proxy, leaving the app during the question, a company, and
  everything added later (names found by Golpo, several sources, reading aloud, preparing while charging).

## If something goes wrong

Ctrl-C once is enough: the command removes the test copy and compares versions before it ends. If the cable came out or
the computer stopped in the middle, connect the device again and run

```sh no-check
make e2e-android-clean
```

It removes the test copy and nothing else. The next `make e2e-android` also starts by removing one that was left. By
hand: uninstall "Golpo test" on the device like any app; check the name, yours is "Golpo" or "Golpo Open".

- **"could not be installed"**: some devices ask on their screen, or block apps installed over USB (on Samsung, Auto
  Blocker). The command changes no such setting; decide that yourself.
- **"stopped by itself"** or **"no result"**: look in `build/e2e-android/<journey>.log` (what the test printed) and
  `<journey>.device.log` (the device log of the test copy's own process).
- **"CHANGED DURING THE RUN"**: something else installed, updated or removed your Golpo meanwhile, for example a store
  update. The line shows both versions.

## Adding a journey

One list serves both commands. Write the journey in `app/integration_test/` as a normal widget test whose `main` declares
the tests, add it to `app/integration_test/e2e/journeys.dart` and `tools/e2e-android/journeys.mjs`, and give it a host
wrapper in `app/test/e2e/` when it can run there. Files it reads from the repository go into `tools/e2e-android/fixtures.mjs`: a
device has no checkout. A journey that cannot run on a platform gets `skip: { ios: 'why' }` (or `android`) in
`journeys.mjs`; never leave it out of the list. When a pass does not tell everything, for example that a part could not run,
the journey calls `report` (`app/integration_test/e2e/environment.dart`), and the command prints the line under the result.

A journey with `simulatedTime: true` must replace every platform part whose answer it waits for, the audio session and
the media controls included. The device answers through the real event loop, and that stands still while the test only
pumps simulated time, so the step would wait for ever.
