# Design

## The trial (2027-01-01, Galaxy Tab S8 class, Android 16, seven chapters, two narrators)

| | TinyASR | Spectra of the system voice | 15 s of system recognition every 2 min |
| --- | --- | --- | --- |
| Error, median per chapter | 0.12 s | 0.5 to 0.9 s | 1.0 to 1.7 s |
| 90 % of places within | 0.5 to 0.8 s | 1.6 to 3.0 s | 2.8 to 4.4 s |
| Right sentence | 91 to 96 % | 80 to 92 % | not measured |
| An 8 hour book | 12.7 min | 17 to 20 min | 21 to 22 min |
| Missing text | 28 of 28 cuts, nearly all from 12 words on | often missed under a minute | only over about 100 s |
| Permission | none | none | microphone on Android |

Memory of the app at most 490 MB, of the map about 2 KB a chapter. Six chapters in one file of three hours: every start within 1.7 s. 4 threads 37 times, 2 threads 29 times, 1 thread 22 times as fast as listening. The spectral way took 3.3 % of the battery for an 8 hour book; TinyASR's battery use, all iPhone figures and other languages and books are NOT measured yet.

## Decisions

### D1. TinyASR, from a pinned source
The library is `dkaraush/tinyasr` at commit `82df8aaa266baacd80f54f80459028dd24e55b31`, or a later one that was read first. Never one before `ded454fb88`: until then the licence was GPL. No dependencies, no build script. It is built from source, in the repository or fetched by commit and checked by hash, for Android arm64 and for iPhone and its simulator. No binary is committed without a script that makes it again. The toolchain version is pinned like Flutter's. An Android device or emulator without arm64 has no maps; the app still builds and runs there.

One small C interface stands between the app and the library: open speech data, give it 16 kHz sound, take words with times, stop. The rest of the app does not know TinyASR.

As built (task 1.1):

- **The source is in the repository** (`packages/golpo_speech/native/tinyasr`, 0.7 MB), as the JavaScript engine is: unchanged, with its licence, a check sum for every file (compared by a test) and a script that fetches the same commit again. Fetching at build time was refused: a build would need GitHub, an update could not be read as a difference, and the hosted build would have one more thing that can fail.
- **Gradle and Xcode call nothing new.** The library is a build hook of Dart (`packages/golpo_speech/hook/build.dart`), which Flutter starts from both and `dart test` starts on the Mac. Flutter runs it again only when a file it names has changed (about 20 seconds then, nothing otherwise), packs the library into `lib/arm64-v8a`, and on the iPhone makes a framework of it that is signed with the app. Nothing is downloaded by the app. `build.gradle.kts` and the Xcode project are not touched.
- **rustc without Cargo.** There are no dependencies, so there is nothing to resolve; and no settings in a person's home folder can change the build.
- **The version of Rust** is `RUST_VERSION` in `tools/versions.env`, with a check sum for each part in `tools/container/checksums.txt`. `tools/container/install-rust.sh` unpacks it into `~/.cache/golpo/rust` (830 MB, shared by all checkouts; `make setup` starts it) or, on the hosted build and in the container, into `/opt/golpo-rust`. No rustup, no Homebrew, no PATH, no shell profile. The hook looks in these two folders only. The workflow file and its rights do not change: the step that installs the Android SDK installs Rust too.
- **Without Rust** an app build stops with one sentence that says what to run. Tests run; the few that need the library skip and say why. The same holds for the speech data, which no test downloads.
- **Without arm64** (Android on 32 bits or Intel, the simulator of an Intel Mac) there is no library, the app builds and runs, and the recogniser says `unsupported`.
- **Faults.** Rust unwinds inside the library only; every function of the C interface catches it and returns a code. Its text is dropped, because it could hold a word of the book. No message of TinyASR passes the border either, only a code, and the Dart port throws one type, `HearingFailure`, with a kind.
- **The port** is `WordRecogniser` in `golpo_core`, with `FakeWordRecogniser`; the real one is `NativeWordRecogniser` in `golpo_speech`, an isolate for each opened speech data. A stop gets in between two sentences. The number of threads changes between two recordings, not within one: the worker of task 2.2 ends the recording and goes on with a new one at the same place.
- **For task 1.4:** the same C functions (`native/golpo_speech.h`) are exported from `libgolpo_speech.so` and from the framework `golpo_speech`, for a decoder that hands the sound over on its own thread. Keeping the work on the fast cores belongs to that thread.
- **Size:** the library is 0.91 MB. The store app grows from 35.92 to 36.84 MB (release APK, arm64) and from 38.60 to 39.54 MB (iPhone app, release, unsigned; packed 16.01 to 16.46 MB).
- **Not in the dev container on an Apple silicon Mac:** podman's emulation crashes on rustc, so the image there is made without it and Android builds in it stop with the sentence above (they had failed on such a Mac before). An Intel Linux computer, like the hosted build, is not affected.

### D2. Speech data is downloaded, not shipped
`models/en-ru-uk.tzf.gz` (33.4 MB) and the voice detector `silero_vad.onnx.gz` (1.9 MB, MIT), if the library needs it, come from the model repository at revision `688bb321efd4609a4ff1378647faba0a6ce4e48e`, over HTTPS, with size and SHA-256 fixed in the app; anything else is deleted unopened. The request carries nothing about the listener, the book or the device. Golpo asks first and names the size and the host. It follows "Download over Wi-Fi only". The data can be removed in Settings. Unpacking has a size limit. The reader of the data is native code that reads a downloaded file: the hash is checked before it is opened, every time it is installed. At a start of the app only the sizes are looked at; the hashes of the installed files are checked once more before the native code first opens them in that run, and a wrong file is deleted and the listener told.

Alternative: in the app's package. Every user would carry 33 MB for one language.

### D3. From words to a map
The comparison of the trial (`core/heard.inc` in the trial app) is written anew in Dart in `golpo_core`, in an isolate: runs of words that stand once on each side first, the rest exactly in between. So it can be tested without a device and serves both platforms. Words of the text are counted as in `WordIndex`.

- **Refused** when under 60 % of the text's words are heard: wrong text, other edition or other language. Golpo keeps the estimate.
- **Gaps** of 8 words or more are kept in the map: sound without text, text without sound.
- **The whole book is compared, not a chapter with a chapter.** The chapter match of `chapter-matching` is a hint where to begin. So a book in one long file and a chapter that ends elsewhere need nothing special.
- **Form:** per audio file, points of time (ms) and word of the text, rising on both sides, thinned so that no word is off by more than 50 ms, with the gaps, a version number and a check sum. Target: under 1 MB for a book.

### D4. Keeping it
Table `audio_text_maps` (schema 13): book, audio file, text, fingerprint of both, version, blob. The words heard so far of an unfinished file are in a file outside the database and are deleted when its map is done. Both go with the book, the link or the text, and are out of date when either file changes. Neither is in the library backup or logged, and the words are not in the device's own backup either.

As built (2.1, 2.3): two tables. `audio_text_map_books` has the text, its fingerprint (SHA-256 and converter version), the listener's stop and a refusal; `audio_text_maps` one row for each audio file with its fingerprint (length and size), its map and the name of its file of words. Cascades remove all of it with the book, the text and the audio file. A finished map is not changed any more; the map of a later run gives up the words its finished neighbours have. Measured with a recorded chapter: 22 kB of map and 95 kB of words for an hour.

The words heard (2.3): the device's own backup (Google, iCloud) copies the whole database file, so they are in `HeardWords/` under the storage root, which the Android rules and the iOS mark leave out. One file for each audio file that is not done, private to the app like the speech data, with a random name of 128 bits. It only grows: one record for each piece, with its length and check sums, in one write that is flushed to the device. A record that was cut off is not there and the next piece takes its place; a damaged one is passed over; a file that does not begin with its own name is empty.

The database decides what counts. The row of the audio file names its file, a new row gets a new name, and a file that no row names is never read. So nothing old can come back, whatever was interrupted: the row goes first, the file after it, as soon as the store did it or hears of it (also when a book or a text is deleted elsewhere), and `cleanUp()` at the start removes what is left. If the database cannot keep its side of a piece, the piece is taken out of the file again. A device restored from its backup has the rows without the files and listens again to what was not done. What a file holds is looked at once in a run of the app; after that a minute costs one write of that minute.

Alternative: the words in a second database, held back as a whole. A second schema and migration for one list, and no transaction over both either.

### D5. When
- **By itself:** charging, no battery saver, not hot, the book is complete on the device, has a linked text in a language with speech data, and was played in the last 30 days or is the current one. Current book first, from the listener's place on, then from the start.
- **On request:** "Follow the audio" in the Text tab starts at once, also on battery, from the listener's place on, so that following begins after about a minute.
- **One file at a time, in pieces of about 30 seconds**, and the words are kept after each minute of work. A pause, a closed app or a crash loses at most that.
- **Playing goes first:** with playback running at most 2 threads, otherwise 4 on the fast cores. Stops when the system says memory is short or the device is hot. A device with under 4 GB of memory makes maps only on request, after a hint.
- **While the app lives:** in this version the work runs while the app is open or kept alive, as with "Prepare while charging" of `add-book-summaries`; the same scheduler decides. Jobs of the system come later (task 4.2).

### D6. In the Text tab
With a map the sentence being read is marked while following, and the page moves when the sentence leaves the middle part of the screen, not with every sentence. Golpo looks up the next change and sets one timer; it does not poll. "Listen from about here" becomes exact. In sound without text nothing is marked and a quiet line says that this part is not in the text. Listening with the system's recogniser is not started and no permission is asked for in a part with a map. The listener's own correction points are kept, and count again when the map goes away. Reduced motion, screen readers (no announcement for each sentence) and speeds up to the fastest work as today.

### D7. Words on the screen
Settings, "Finding your place": one switch "Follow the audio" with one sentence, the state of the speech data and "Remove". In the Text tab one offer, once per book, and the progress in minutes of audio done. No percent of certainty, no technical words.

### D8. Privacy and honesty
Everything happens on the device. Words heard are content of the book: never in logs, crash reports or backups. The privacy declarations do not change, apart from naming the host of the speech data. Licences of TinyASR, its data (trained on YODAS v3, CC BY 3.0) and Silero go to the About page.

## Risks

- **Young library** (public for a few weeks, native code): pinned, read before each update, fed only with our own decoded sound and checked data; a crash must not repeat: a file that brought the app down is left out until the listener asks again.
- **Four other people sent changes before the licence changed**; whether they agreed is not written down. Small; named to the owner.
- **The model names three languages in one file**, only English was tried.
- **Figures of one book.** Task 4.1 tries others before the switch is on by default.
