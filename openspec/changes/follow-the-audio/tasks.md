# Tasks

## 1. The parts

- [x] 1.1 (security review) TinyASR in the build, after D1: the library from its pinned source for Android arm64, iPhone and simulator, behind a small C interface with a Dart port and a fake; the toolchain in `make setup` and in the hosted build; builds without arm64 still work; licences on the About page; app size before and after (verify: `make build-android-host`, an iPhone simulator build, and a host or simulator test that recognises a few seconds of the public-domain test recording; model: opus; depends: none)
- [x] 1.2 From words to a map, after D3: comparison, gaps, refusal, compact form and look-up in both directions in `golpo_core`, in an isolate, with tests on made-up words, cuts, foreign text, a whole book in one file and broken bytes (verify: `cd packages/golpo_core && fvm dart test test/companion/map`, a book of 200,000 words in under 10 s on the Mac; model: opus; depends: none)
- [x] 1.3 (security review) Speech data, after D2: question, download, check, unpacking with a limit, removal (verify: `cd app && fvm flutter test test/features/companion_text/speech_data`; model: opus; depends: none)
- [ ] 1.4 (security review) Sound for the recogniser: a whole audio file of the book decoded in pieces to 16 kHz and recognised natively on both platforms, with the player's own time in every format, pause, stop and thread count; a failed `open` of the recogniser also closes the port of its isolate (left over from the review of 1.1) (verify: the time tests of LOC-605 for the new way, tests on the simulator and the emulator; model: opus; depends: 1.1)

## 2. Making maps

- [x] 2.1 Table `audio_text_maps`, schema 13, and its life after D4 (verify: migration and store tests, `make test`; model: sonnet; depends: 1.2)
- [ ] 2.2 The worker after D5: order, charging, heat, battery, memory, playing, going on after a stop or a crash (verify: tests with fake clock, power and recogniser for every scenario of "Maps are made while charging" and "A map on request"; model: opus; depends: 1.3, 1.4, 2.1)
- [x] 2.3 Words heard leave the database: the device's own backup (Google, iCloud) copies the library database, so the words of an unfinished map are kept in files in a folder that is held back from it, next to the speech data or the texts; the table `heard_pieces` goes away again inside schema 13, which no build has carried yet; same interface, same guarantees after a crash (verify: the store's contract tests, the backup exclusion tests of both platforms, `make test`; model: opus; depends: 2.1)

## 3. What the listener sees

- [ ] 3.1 The Text tab follows after D6 (verify: `cd app && fvm flutter test test/features/player/text`, goldens looked at on phone and tablet; model: opus; depends: 2.1)
- [ ] 3.2 Switch, offer, progress and messages after D7 (verify: `cd app && fvm flutter test test/features/settings test/features/player/text`, goldens looked at; model: opus; depends: 2.2, 3.1)
- [ ] 3.3 Guide, privacy texts, notes for the store review, what's new and the landing page (verify: `make check-docs`; model: sonnet; depends: 3.2)

## 4. On devices

- [ ] 4.1 Device test with other books, a phone and an iPhone: accuracy, battery, memory, heat; then the owner decides whether the offer appears by itself (verify: figures in docs/device-tests.md; model: opus; depends: 3.2)
- [ ] 4.2 Work with the app closed: jobs of the system, after the overnight figures of the trial app (verify: an overnight run on the tablet; model: opus; depends: 4.1)
