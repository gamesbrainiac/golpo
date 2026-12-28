# Tasks

Order: iPhone before Android, because the owner tests there first. Group 4 waits for the owner's answer to design D6 and holds up nothing else.

Can run at the same time without touching the same files: 1.2, 2.1, 3.1 and 5.1 together; then 3.2 beside 5.2 and 5.3; then 6.1 beside 6.2; 7.1 and 7.2 beside group 6; 8.3 beside everything. 3.2 and 3.3 share files and run one after the other, as do 6.2 and 6.3, and 8.1 and 8.2.

## 1. Plan and scenarios

- [x] 1.1 Try the system's recognition on a Mac and write this change (verify: `npx openspec validate locate-by-listening --strict` passes; model: opus; depends: none)
- [x] 1.2 Write `features/locate-by-listening/*.feature` with every scenario of the spec, tagged `@wip` with the id of the implementing task, with failing steps, and register `locate-by-listening:locate-by-listening` in `tools/trace/in-progress.txt` (verify: `make trace` passes, `bash tools/bdd/sync-features.sh --check` exits 0 and `make bdd` lists the scenarios as deferred, none undefined; model: sonnet; depends: 1.1)

## 2. Search

- [x] 2.1 Find recognised words in the companion text, in pure Dart (`packages/golpo_core/lib/src/companion/listening/`, design D4): numbers as digits and as words alike, search around the estimate, in the matched chapter, its neighbours and the whole text, answer sure with chapter, word and index of the last agreeing word, or not sure (verify: `cd packages/golpo_core && fvm dart test test/companion/listening` passes with samples of the trial, the alphabet passage, an announcement, music, silence and a sentence that occurs twice; model: sonnet; depends: none)

## 3. iPhone

- [x] 3.1 Add the port `SpeechWindowRecogniser` with its results and reasons and a fake for tests to `packages/golpo_core/lib/src/companion/listening/`, and the channel adapter in `app/lib/platform/listening/` (design D1): word times, cancel, low power and heat, an answer for a missing native side (verify: `cd app && fvm flutter test test/platform/listening` passes with each answer, an unknown answer, a cancel and a late result after a cancel; model: sonnet; depends: 1.1)
- [x] 3.2 Cut the window and recognise it on iOS 26 and later in `app/ios/Runner/Listening/` (design D1 to D3, D5): `SpeechTranscriber`, then `DictationTranscriber`, installed languages without a question, loading only through `prepare`, low priority, cancel (verify: `make test-ios-rules` passes with new checks for the engine choice, the language status and the cut of an M4B and of an MP3 with variable rate at the player's time, and `make build-ios-store` builds; model: opus; depends: 3.1)
- [x] 3.3 Add `SFSpeechRecognizer` for iOS 16.1 to 18, only on the device, with `NSSpeechRecognitionUsageDescription` and the permission asked only in `prepare` (verify: `make test-ios-rules` passes with a check that no request is made when `supportsOnDeviceRecognition` is false, and that every request has `requiresOnDeviceRecognition`, and `make build-ios-store` builds; model: opus; depends: 3.2)

## 4. Android (only after the owner's yes to design D6)

- [ ] 4.1 Owner's answer: may Golpo ask for the microphone permission on Android for this feature (verify: the answer stands with its date in `openspec/config.yaml`; with a no, 4.2 and 4.3 are dropped and the spec says "iPhone only"; model: haiku; depends: 8.5)
- [ ] 4.2 Recognise a window on Android 13 and later in `ListeningChannel.kt` (design D6): on-device recogniser only, audio through a pipe, stop within 500 ms when the pipe is not read, `RECORD_AUDIO` asked for only in `prepare` after an explanation, language data after a yes (verify: the Kotlin unit tests pass with an unread pipe, a refused permission, a missing language and no on-device recogniser, a test finds no call of `createSpeechRecognizer(`, and `make build-android-host` builds; model: opus; depends: 3.1, 4.1)

- [ ] 4.3 Show the switch on Android 13 and later with a text that names the microphone question, and extend the journey of 8.2 by `support` and a real recognition where it is ready (verify: `cd app && fvm flutter test test/features/settings` passes for Android, and `make e2e-android ONLY=listening`, run by the lead, prints a pass and says whether real recognition ran; model: opus; depends: 4.2, 6.1, 8.2)

## 5. Points and the decision when to listen

- [x] 5.1 Store automatic points in `text_heard_points` with migration `m0009_heard_points.dart` and the rules of design D7: own points win, not in the backup, removed on unlink, replace, conversion, changed match, clear and delete (verify: `cd packages/golpo_core && fvm dart test test/companion test/library` passes with the migration from version 8 with data kept, each way of removal, a backup without the points and a property test that both kinds together stay increasing; model: opus; depends: 1.1)
- [x] 5.2 Use both kinds of points in `ChapterEstimateSource` and in the counts of "Clear corrections" (verify: `cd packages/golpo_core && fvm dart test test/companion/position` passes, and all tests of the estimate that existed before pass unchanged; model: sonnet; depends: 5.1)
- [x] 5.3 Add `ListeningPolicy` and the service that joins trigger, recogniser, search and store in `packages/golpo_core/lib/src/companion/listening/` (design D5, D8): one at a time, cancel, 10 s limit, Undo, suggestion for another chapter, words never logged (verify: `cd packages/golpo_core && fvm dart test test/companion/listening` passes with a test for each skip reason, a cancel at each step, a late result, and a log that holds no recognised word; model: opus; depends: 2.1, 3.1, 5.1)

## 6. Screens

- [x] 6.1 Add the switch to Settings with its sentence, the reasons why it cannot be on, the question before language data is loaded and the way to the system settings; hidden on Android until 4.3 (design D9) (verify: `cd app && fvm flutter test test/features/settings` passes for each answer of `support`, at 320 points with 200 % text, by keyboard and with screen reader labels; model: sonnet; depends: 3.1, 1.2)
- [x] 6.2 Text tab: triggers on pause and on opening, "Find my place", the states listening, found, not sure and not available, and Undo (`app/lib/features/player/text/listening/`) (verify: `cd app && fvm flutter test test/features/player/text` passes with each state, free reading left alone, one announcement, 320 points with 200 % text, and playback that gets no command; model: opus; depends: 5.2, 5.3, 1.2)
- [x] 6.3 The line for another chapter with "Match this chapter" and "Not now" (design D8) (verify: `cd app && fvm flutter test test/features/player/text/listening` passes with accept, Undo, refuse and an unmatched audio chapter; model: sonnet; depends: 6.2)
- [x] 6.4 Ear and position as icon buttons in the top row of the Text tab beside Contents and Appearance, their states by colour, shape and spoken name, messages that go by themselves, a long press that shows the reason again, Undo below the text as before (owner's request of 2026-12-27) (verify: `cd app && fvm flutter test test/features/player/text` passes with goldens of every state in light and dark, at 320 points with 200 % text, by keyboard and with spoken names, and more lines of text are visible than before at 390 points; model: opus; depends: 6.3)
- [x] 6.5 Explain a failure of listening: own messages for unreadable audio, recognition and search, one more try after a passing failure, and the last attempts in Settings with cause and Copy; find what fails with common audiobook files on the Mac and fix it (owner's report of 2026-12-27) (verify: `make test-core`, the iOS listening checks and `cd app && fvm flutter test test/features/settings` pass, each with a case per cause, and a test proves that no word, title or path is in the attempts; model: opus; depends: 6.3)
- [ ] 6.6 Take the position button out of the top row while listening is switched on and usable (owner, 2026-12-28: "there's no need to have the Live location button anymore if this feature is enabled. Just listen and adjust position"): a tap on the ear turns following on at once and goes to the estimated place, then listening corrects it; the button stays where the ear cannot work and as the red notice of an audio chapter without a text (verify: `cd app && fvm flutter test test/features/player/text` passes for listening on, off and unavailable, after scrolling away and with a place that is not found; model: opus; depends: 6.5)

## 7. Privacy and documents

- [x] 7.1 Privacy: write the declarations of design D10 for both stores into `docs/platform-config.md`, and add a check that the iPhone app has the speech text, no microphone text and an unchanged privacy manifest (verify: the new check fails on a copy of `Info.plist` without the speech text, and passes on the real one; model: sonnet; depends: 3.3)
- [x] 7.2 Documents: how listening works, what it needs and when it does nothing, in `docs/chapter-matching.md` and `docs/companion-texts.md`, whose sentences "no speech recognition" are corrected, and one line in `README.md` (verify: `make check-docs` passes and no page says that there is no speech recognition; model: haiku; depends: 5.3)

## 8. Devices and close

- [x] 8.1 Journey `listening` for the iPhone simulator (design D11): the way from pause to the found place with a fake at the port and the real file, then the real `support` with its answer printed, and a real recognition only where it is ready (verify: `make e2e-ios ONLY=listening` prints a pass and says whether real recognition ran, the wrapper test in `app/test/` passes on the host, and `make e2e-ios` passes with all journeys; model: opus; depends: 3.3, 6.3)
- [x] 8.2 The same journey on the tablet, with the fake at the port, and a check that Android shows no switch and starts nothing by itself (verify: `make e2e-android ONLY=listening` prints a pass, run by the lead; model: sonnet; depends: 8.1)
- [x] 8.3 Write `docs/listening-iphone-checklist.md`, at most one page: turn it on (no permission dialog on iOS 26 and later), pause at ten places of a real book and count found, not sure and wrong, a chapter start with an announcement, an own point that must stay, Undo, flight mode, low power mode, sleep timer, the battery page after an evening (verify: `make check-docs` passes; model: haiku; depends: 1.1)
- [ ] 8.4 Owner-run: the checklist on the iPhone with a real narrator (verify: the owner reports the counts, no place was wrong with "Place found", and the thresholds of 2.1 are confirmed or a task to change them exists; model: haiku; depends: 8.1, 8.3)
- [ ] 8.5 Record what the iPhone showed in design D9 and D11 (dialogs, language data, time, hits) and put the question of D6 to the owner with it (verify: `npx openspec validate locate-by-listening --strict` passes and the design names the device and the date; model: sonnet; depends: 8.4)
- [ ] 8.6 Remove the last `@wip` tags of this change and run every proof on the finished state (verify: `make check`, `make trace` and `make e2e-ios` pass, and no scenario is deferred to a task of this change except Android ones while 4.1 is open; model: sonnet; depends: 6.1, 6.4, 6.5, 7.1, 7.2, 8.1, 8.2)
