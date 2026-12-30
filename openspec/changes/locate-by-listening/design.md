# Design

## Context

See proposal.md (Why). This change builds on design D16 of `add-companion-texts`: `PositionMap`, `insertCorrection` and `CorrectionPointStore` in `packages/golpo_core/lib/src/companion/position/`, and the Text tab in `app/lib/features/player/text/`. Requirements are in `specs/locate-by-listening`; this document explains how.

| Area | Location |
| --- | --- |
| Search for the words, decision when to listen, service, port | `packages/golpo_core/lib/src/companion/listening/` |
| Automatic points, their part in the estimate | `packages/golpo_core/lib/src/companion/position/heard_points.dart`, `position_map.dart` |
| Table and migration | `packages/golpo_core/lib/library/db/tables.dart`, `migrations/m0009_heard_points.dart` |
| Channel adapter | `app/lib/platform/listening/` |
| iPhone | `app/ios/Runner/Listening/` |
| Android | `app/android/app/src/main/kotlin/me/nafiulis/golpo/listening/ListeningChannel.kt` |
| Switch | `app/lib/features/settings/listening_section.dart` |
| Text tab | `app/lib/features/player/text/listening/` |
| Gherkin | `features/locate-by-listening/` |

## Goals / Non-Goals

**Goals:** a better place in the text after a pause, with no model in the app, no audio leaving the device, and a cost that nobody notices.

**Non-Goals:** following word by word, listening ahead, recognising for any other purpose, a second recognition engine of our own.

## The trial (2026-12-27)

A Swift program outside the repository ran Apple's on-device recognition on a Mac (macOS 27.2). **The speech was synthetic**: no LibriVox recording was on the Mac and nothing was to be downloaded, so five voices of macOS read seven chapters of "The Beacon Second Reader" (public domain, 23,842 words), stored as 64 kbit/s MP3. A human narrator, an accent or an old recording will be recognised less well. The numbers show that the way works and what it costs on a Mac; they are no promise of a hit rate on an iPhone.

21 places, `en_US`. "In place" means that a simple search of the whole book ended at most 3 words from the truth. Time includes cutting the window. Processor time is that of the program alone; the work in system processes and on the Neural Engine is not in it.

| Window | `SpeechTranscriber`: time median / longest | processor | words right (median) | in place | `DictationTranscriber`: time median / longest | processor | words right (median) | in place |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 5 s | 0.20 / 0.49 s | 15 ms | 91 % | 20 of 21 | 0.29 / 0.46 s | 22 ms | 87 % | 21 of 21 |
| 10 s | 0.30 / 0.50 s | 23 ms | 94 % | 20 of 21 | 0.48 / 0.74 s | 40 ms | 92 % | 21 of 21 |
| 15 s | 0.40 / 0.53 s | 32 ms | 94 % | 20 of 21 | 0.72 / 1.76 s | 63 ms | 91 % | 21 of 21 |
| 20 s | 0.49 / 0.64 s | 40 ms | 96 % | 20 of 21 | 1.00 / 1.90 s | 80 ms | 93 % | 21 of 21 |

- The one miss is a passage that recites the alphabet twice, which `SpeechTranscriber` writes as one long word. It is a case for "not sure".
- With 5 s the second best place scored up to 0.95 of a full match, with 15 s at most 0.56. 5 s is too short to be sure.
- Runs of words that occur once in the book: 3 words 83 %, 5 words 97 %, 8 words 99 %.
- Silence and a generated chord as music gave no words at all (one sample of each at each length). Music under the voice changed nothing (3 of 3 places at each length).
- A spoken chapter announcement gives fluent words that are not in the text ("section 15 of the beacon 2nd reader ..."). When the window ended there, the best place was wrong and agreed in only 17 to 23 % of the words.
- Numbers come back as digits: "2nd", "10 sets" for "ten sets". The search must treat both alike.
- Cutting 15 s out of a ten-hour file took 83 to 102 ms (M4B), up to 145 ms (MP3, variable rate) and up to 190 ms (MP3, constant rate), at the right place also near the end.
- Neither transcriber asked for a permission; the speech permission stood at "not determined" throughout. `SFSpeechRecognizer` was not measured, because it needs that permission; Apple says that `DictationTranscriber` uses the same models.

## Decisions

### D1. One port, three engines on iPhone
`SpeechWindowRecogniser` (Dart, in `golpo_core`) has five calls: `support(language)`, `prepare(language)` (permission, language data), `recognise(request)`, `cancel()` and `load()` (low power mode and heat, for D5). The adapter speaks to the channel `golpo/listening`. Native code cuts the window and recognises it in one call, so audio never passes through Dart.

A recognition that failed carries a technical cause for the app's problem log, so that a failure on a real iPhone can be explained: a fixed word of ours, or domain and code of the system's error and of the one under it, and the name of Apple's class that was used. The text of a system error is never passed on, because it could quote what was heard; the channel adapter drops everything that does not have this form. The Text tab shows nothing of it; the listener can read and copy it under "Last attempts" in Settings (D9b). A `prepare` whose reservation or download failed says so in the same form.

`support` answers `ready`, `needsDownload`, `needsPermission`, `permissionRefused`, `languageUnsupported` or `deviceUnsupported`. iPhone takes the first engine that supports the language:

1. iOS 26 and later: `SpeechTranscriber`, when `isAvailable`. Users in Apple's forum report `false` on iPhone 11 and iPhone SE (2nd generation); Apple's page only says to ask.
2. iOS 26 and later: `DictationTranscriber`, which Apple calls "compatible with older devices". This is an addition to the lead's design: it closes the gap of those iPhones without a permission dialog.
3. iOS 16.1 to 18: `SFSpeechRecognizer`, only if `supportsOnDeviceRecognition` is true, always with `requiresOnDeviceRecognition = true`. Apple: "The request only honors this setting if the supportsOnDeviceRecognition property is also true", so the check comes before every request.

**`ready` needs more than an installed language.** Seen on 2026-12-27 in a new iPhone simulator (iOS 27.2): `installedLocales` of `DictationTranscriber` named English, `bestAvailableAudioFormat(compatibleWith:)` was nil, and no recognition could run. Apple: the format is nil "if the specified modules require you to install additional assets". So an engine is `ready` only when the language is installed and there is a format for exactly the module we use. Asking for it on a Mac the same day took 1 to 8 ms, reserved nothing, and was right for both transcribers: a format for the installed languages, also without a reservation, and nil for German, Dutch and French, which were not installed. Installed without a format:

- An engine after it that is `ready` is used instead. This is the only case in which a language whose data could be loaded gives way to the next engine.
- Otherwise the answer is `needsDownload`, and `prepare` reserves the language and installs what the module needs.
- When `prepare` ended without an error and there is still no format, that engine answers `languageUnsupported`, and the next one is prepared at once, because the listener has agreed already. When none works, the listener reads that this device does not recognise the language, and is not asked to download again and again. This is remembered in memory only: the next start of the app tries again, and a format that appears later counts at once. After a `prepare` with an error it stays `needsDownload`.

**One more try.** When a recognition fails, or the system ends it, or the engine says it is not ready although `support` said so, Golpo asks once more with the same window and inside the same 10 seconds. The second request names the engine that failed (`avoiding`); another engine that is ready is taken instead, and without one the same engine tries again. A cancelled recognition is waited for until its analyzer has really ended, so that the next one never meets it. There is no third try. None follows after a cancel by the listener or for audio that cannot be read. An automatic run asks for power and heat again first and gives up quietly when the phone is hot or in low power mode.

Nothing else is tried. Alternatives: a shipped model such as Whisper (excluded by the owner); `SFSpeechRecognizer` alone (a permission dialog for everybody, and older models).

### D2. The window
15 seconds, ending at the current position in media time (playback speed plays no part), clipped to the start of the audio file and of the chapter: the end of the chapter before belongs to another text chapter and would be found there. Under 8 seconds nothing is started automatically; on request 3 seconds are enough to try. The lead's range was 10 to 15 s: the trial shows that 15 s costs about 0.1 to 0.25 s more than 10 s and separates the best place better.

iPhone reads the book's own file through the same resolved file access as the player (linked files hold a bookmark), mixes to one channel and converts to `bestAvailableAudioFormat`. The time must be the player's in every file, so there are two ways (LOC-605, measured on 2026-12-27 on a Mac with files whose tones tell the time):

- **MP4 (M4B, M4A): `AVAssetReader`.** It goes by the table in the file, as the player does. In files of up to 80 hours it was right within 0.2 s of the player's time and cut a window in about 20 ms, the first one in about 0.2 s.
- **Everything else: `ExtAudioFile` over read callbacks (`AudioWindowFile`)**, which counts the audio. It was exact also in long MP3 with variable rate, where `AVAssetReader` cut up to 188 s away and with precise timing needed seconds. It also takes over in an MP4 at a damaged piece, but only when the file is one plain piece, because only there counting gives the player's time.

`AVAudioFile`, the first choice, also counts, and goes by the file's name. What it did where the two ways differ:

| File | Player | `AVAudioFile` | Now |
| --- | --- | --- | --- |
| M4B joined from parts, with one format description for each | plays | cannot be read after the first part, every time | right |
| M4B whose audio starts 5 s late (edit list) | plays | 5 s off, without an error | right |
| M4B of 120 pieces of slightly odd length | plays | 2.3 s off after 16.7 h | right |
| M4B, AAC, FLAC or Opus named `.mp3`; M4B named `.aac` | plays | cannot be opened | right |
| M4B with its table first and its end missing | plays what is there | cannot be opened | right up to the missing part |
| M4B with a damaged piece inside the window | plays | the window fails | silence for the piece, the time stays right |
| Ogg (Opus, Vorbis) | plays | an Objective-C exception, which ends the app | refused before that by the player's clock, see below |

AAC-LC, HE-AAC, HE-AAC v2, ALAC, AC-3, E-AC-3, 5.1 sound, a chapter or cover track before the audio, fragments and QuickTime files are right too. xHE-AAC could not be made on this Mac and is not tested. An MP3 with 40 kB of noise in the middle is cut about 5 s off after the noise; that was so before and is not solved. The checks make most of these files themselves. The buffer lives in memory only.

The shared audio session is not touched. A streamed or partly downloaded book is used only when the whole window is on the device.

**The player's clock.** AVPlayer finds a time in an MP3 with a variable rate by a table of 100 steps in the header, or by a guess without one, and its clock keeps that error after a seek, a chapter start and a resume. The window would be other audio than what was heard and "Place found" a wrong place. So `PlayerClock` looks at the first 256 KiB of the audio, once per file, and `recognise` answers `clockUncertain` before anything is recognised:

| File | Worst error, about 120 places, Mac, 2026-12-27 | Trusted |
| --- | --- | --- |
| M4B, MP3 with constant rate, WAV | M4B and MP3 at most 0.03 s in 1000 s; WAV not measured | yes |
| MP3, variable rate with a header | 300 s 1.6 s; 420 s 1.5 s; 480 s 2.2 s; 1000 s 3.3 s; 1800 s 6.4 s; 3600 s 11 s | up to 420 s |
| MP3, variable rate without a header | 188 s in 1000 s | no |
| Ogg (Opus, Vorbis) | up to 22 s | no |
| VBRI header, other kinds | ADTS and FLAC up to about 4 s in 300 s; VBRI not measured | VBRI no; others when surely shorter than 420 s |

Without a header a constant rate is told from the frames in those 256 KiB, so a file that begins evenly and varies later would be trusted wrongly. Precise timing in the player would make every clock right, but delays the first sound of a ten-hour MP3 by 7 to 8 s; it is a task of its own (`add-playback` 6.8).

### D3. Language
The language of the companion text; when it is unknown, the language of the app. The switch in Settings asks about the languages of all linked texts, and about the app's language only when no linked text says its language: one ready language is enough, a language the device does not know is only a note, and only the device itself or a refused permission keeps the switch off. `supportedLocale(equivalentTo:)` picks the region. A wrong guess gives words that are not in the text, so "not sure", and no harm.

The status has a trap, seen in the trial: a language that is installed but not reserved by the app reports `supported`, not `installed`. So `support` first looks at `installedLocales`. Installed: `reserve(locale:)`, no question. Otherwise `needsDownload`, and only after the listener's yes `assetInstallationRequest(supporting:)` and `downloadAndInstall()`. Apple: the assets are "downloaded from Apple's servers and managed by the system", shared between apps, and limited to a number of languages per app (5 on this Mac). At the limit `prepare` releases one that no linked text uses (Dart passes the languages in use); `recognise` never releases one. For a language without a region (`en`) the system's choice changes from call to call, so Golpo asks for the usual region (`en-US`) and takes another installed one before it asks about a download. For iOS 16.1 to 18 we found no documented call that loads a language: the text points to the dictation languages in the system settings, to be checked on such a device.

### D4. From words to a place
LOC-201 owns the search (`listening/`): normalise, numbers as digits and words alike, run-based candidates, order: around the estimate, matched chapter, neighbours, whole text. It answers `sure(chapter, word, index of the last agreeing word)` or `notSure`. The trial suggests as a start: at least 8 agreeing words, at least 60 % of the recognised words, and the second best place clearly below the best. The real thresholds are set by its tests with `samples.json` of the trial, and must be looked at again with a human narrator (task 8.4).

The point is not "end of the window is the last word", as the lead's design implied: the last words are often cut or wrong. The recogniser gives a time for each word, so the point ties the time of the last AGREEING word to its place in the text. Where a system gives no times, the end of the window stands in, less the words after the last agreeing one.

### D5. When to listen
`ListeningPolicy` is pure Dart: input is the state (switch, foreground, Text tab, playing, reason of the pause, sleep timer, low power, heat, points near, last cancelled) and a trigger; output is listen, skip with a reason, or cancel. Rules as in the spec. A pause must last 1 s, so that a double tap costs nothing. Opening the tab during playback is allowed, because recognition reads the file beside the player; playing on then does not cancel it. A pause by the sleep timer does not count: the listener is asleep. "Find my place" does run then: who taps is awake. "Near" is 60 s of audio. A cancelled or unsuccessful attempt counts for 15 s of audio, because the next window would be mostly the same seconds. Playing on cancels only what a pause started: a requested place stays true. Of two recognitions that contradict each other the newer wins: near an old point nothing runs by itself, so the listener asked for the newer one. On iPhone, low power is `isLowPowerModeEnabled` and hot is `thermalState` `serious` or worse; on Android `isPowerSaveMode` and `THERMAL_STATUS_SEVERE` or worse. The time limit is 10 s, about five times the longest run of the trial; on Android it is 25 s, because the audio goes in at a pace (D6): 5.3 s, and 15.4 s more when an empty answer is tried again.

Recognition runs at low priority (`SpeechAnalyzer.Options`), without keeping the model in memory afterwards.

### D6. Android needs an answer from the owner first
Google's class documentation: "the application must have RECORD_AUDIO permission to use this class". A file does not change that. In Android's source, `RecognitionService.dispatchStartListening` skips only the first check when `EXTRA_AUDIO_SOURCE` is there; `checkPermissionAndStartDataDelivery` then still demands `RECORD_AUDIO` and otherwise answers `ERROR_INSUFFICIENT_PERMISSIONS`. So the listener sees Android's question whether Golpo may record audio, for a feature that does not record.

There is a second problem. Google on `EXTRA_AUDIO_SOURCE`: "If this extra is not set or the recognizer does not support this feature, the recognizer will open the mic for audio". We found no documented way to ask beforehand whether a recogniser supports it. Our rule "never the microphone" can therefore not be promised for every Android device.

So: no Android code and no permission before the owner has agreed. If yes, only from API 33 (`EXTRA_AUDIO_SOURCE`), only `createOnDeviceSpeechRecognizer` when `isOnDeviceRecognitionAvailable`, never `createSpeechRecognizer` (its documentation says that audio is likely to go to servers, and `EXTRA_PREFER_OFFLINE` "may have no effect"). The audio goes through a pipe; if nothing is read from it within 500 ms the recognition is cancelled, the feature is switched off and marked as not possible on this device. That shortens a wrong use of the microphone, it does not rule it out, and the Settings text on Android must say so. Language data: `checkRecognitionSupport` and, after the listener's yes, `triggerModelDownload` (API 33; progress from API 34), which "might trigger user interaction to approve the download". Word times only from API 34 (`EXTRA_REQUEST_WORD_TIMING`). The two on-device calls are marked as deprecated for a coming Android version; that is watched, not solved here.

Until then Android shows no switch. Devices below API 33 never get one. On API 33 and later without an on-device recogniser the switch is there, cannot be turned on and says why.

**Answered (owner, 2026-12-28): "Yes, build it".** The owner was first told that the microphone is never used, then asked again with the facts above, and chose to have the tablet tried first. The trial was a separate small app on the owner's Samsung tablet (Android 16), 15 s of a LibriVox story as 16 kHz mono PCM through a pipe to `createOnDeviceSpeechRecognizer`, `en-US` installed:

| Fed | Words | Time | Microphone |
| --- | --- | --- | --- |
| at normal speed | nearly all of three sentences | 15.3 s | not opened |
| as fast as it was read | most lost, 12 words left | 1.2 s | not opened |
| 8 s of silence | none, error 7 | 8.2 s | not opened |

"Not opened" was seen by `AudioManager.registerAudioRecordingCallback` in the app and by the recording log of `dumpsys audio`, which does list real use by the keyboard. The emulator (API 37) gave the same picture. A second run on the tablet looked for the limit: two pieces of 15 s at 1, 1.5, 2 and 3 times normal speed, two of 8 s and one of 5 s at 1 and 2 times. The words were the same at every speed, and the answer came as the audio ended: 15 s of audio took 15.4 s at 1x, 7.9 s at 2x and 5.3 s at 3x. The microphone stayed closed in all fourteen runs. So on Android the audio is fed at three times normal speed in steps of 100 ms of audio, never without a pace, and the window stays at 15 s as on iPhone. This is one narrator on one device; the pace is one constant, and an empty answer is tried once more at normal speed. A pipe takes 65536 bytes (2 s) before anybody reads it: only more than that proves that the recogniser reads. The recording callback is a second safeguard: if a recording starts while Golpo recognises, Golpo cancels at once and switches the feature off on that device; the listener is told why. The Settings text says that on some devices the microphone could open for up to half a second.

**As built (2026-12-28, tasks 4.2 and 4.3).**

- *Proof of reading.* The pipe is made 16 KiB small (`F_SETPIPE_SZ`), and before the book's audio go as many zero bytes as it holds and 100 ms more. When all of them are in, somebody has read; only then does the book's audio follow. That is 0.6 s of silence, written as fast as it is read. If a device refuses the small pipe, the size it answers is used. The writing end never blocks. The 500 ms count from `startListening`; the recogniser's process was woken just before by `checkRecognitionSupport` on the same object, so that a slow start is not taken for a microphone. Words that arrive although nothing was read count as the same proof against the device.
- *Recordings of other apps.* Android tells an app that a recording runs, not whose it is (package and uid are hidden). So the rule goes by time. What records already when the recognition starts does not count. Any recording that starts during it stops the recogniser at once. Then Golpo looks for one second longer: a recording that ends in that second ended with the recogniser, so it was the recogniser's, and the device is marked. One that goes on is another app's (the keyboard's dictation, a call): the device is not marked, the listener reads that another app began to record, and may try again. If it happens twice in a row without an undisturbed recognition between, the device is marked all the same: a recogniser that keeps the microphone open after `cancel` and `destroy` would look like that. The rule errs on the side of the microphone: a dictation of less than a second at that moment switches the feature off for nothing.
- *A marked device.* The mark is in `golpo_listening.xml`, which no backup takes. `support` then answers `microphoneRisk`, before everything else; the switch goes off, cannot go on, and Settings says why. Only clearing the app's data or a new installation removes the mark.
- *One question for one call.* `prepare` asks for the permission or loads language data, never both, and asks only with `mayAskForMicrophone`, which only the answer to Golpo's explanation sends. A refusal is kept, so Android's second question never comes; the way back is the system settings. A question that was closed without an answer is no refusal. A permission given "only this time" ends with the app: the switch then shows that it is missing. "Find my place" never asks, it points to Settings.
- *The audio.* `MediaExtractor` and `MediaCodec` cut MP4, WAV and FLAC by the time of their samples. For MP3 Golpo counts the frames itself, because the extractor's table is coarse and the player's clock is not: a constant rate is trusted at any length, a variable one only with a table and up to 7 minutes; the rest is "clock uncertain". Ogg is refused. A linked file is opened through its `content:` address, only from Android's own providers for files on the device.
- *Word times* (API 34) are not asked for. Nobody has seen what they count from when the audio comes at three times its speed after 0.6 s of silence, and a wrong time is a wrong place. Without them the end of the window counts (D4). To be tried on the tablet.

**First real run of Golpo's own code (owner's tablet, 2026-12-28): a false alarm.** The recogniser's log shows 0.50 s for loading its model (51:52.283 to 51:52.780) and "ready" right after; Golpo had cancelled at 51:52.733 because nobody had read the pipe within 500 ms, and marked the device for good. `checkRecognitionSupport` wakes the process but does not load the model. `dumpsys audio` shows no recording. So the pipe limit measures a slow start, not a microphone; only the recordings tell of that. What replaces the limit is task 4.4.

**Second real run, with the 3 s limit (same tablet, 2026-12-28 23:57): it works.** The recogniser began to read after 530 ms (the old limit would have failed again), gave 50 words in 6.3 s, and Golpo found the place: chapter 1, word 133, where the clock said about 132. Misses 0; `dumpsys audio` shows no recording during the run.

**Answered (owner, 2026-12-28): "Up to 3 seconds".** This replaces the 500 ms named above.

- The recogniser has 3 s from `startListening` to read the pipe. If it has not, Golpo stops it; the device is not marked, and a listener who asked reads that it did not work this time and can be tried again. An attempt of Golpo's own stays silent.
- Three such misses in a row mark the device, as before. The count outlives the app's process. Only a recognition in which the pipe was read sets it back to 0; one that was cancelled before either happened changes nothing.
- Unchanged: a recording that starts during a recognition stops it at once, with the rule for whose it was; words that arrive although nothing was read mark the device at once.
- The price, which the owner was told: if a device used the microphone without Android reporting the recording, it could be open for up to 3 s, not half a second. The switch's text and Golpo's explanation say 3 seconds.

### D7. Automatic points in their own table
Table `text_heard_points` (schema version 9): `book_id` (cascade), `audio_chapter_id`, `audio_ms`, `text_block`, `word_offset`, `created_at`, key as in `text_correction_points`. An own table, not a column: the listener's store, its backup section and its tests stay as they are.

`mergeAnchors(own, heard)` gives the anchors for `PositionMap.withCorrections`: all own points, and each heard point that is strictly increasing with every own point. Adding a heard point that contradicts an own one stores nothing. Adding an own point deletes the heard ones it contradicts, in the same transaction. Between heard points the newer one wins (`insertCorrection`, same limit per chapter).

A point at the last counted word is an anchor like any other (LOC-609, owner's report of 2026-12-28). `withCorrections` used to drop it, because the chapter's end already names that word; but the end is later. With the narration over 26 s before the audio, and an earlier point 7 s back, a place that was heard without a mistake was stored, answered with "Place found" and not used: the estimate stood at the middle of the last paragraph. Notes under a heading such as "Footnotes" are not counted, so a chapter with notes ends at its last narrated word.

They are not in the backup: they can be found again, like automatic chapter matches, which are not in it either. For the same reason any unlink removes them, also with "Keep file". Everything else that discards own points discards them too: replace, new converter version, changed match, "Clear corrections", deleted audiobook. Whole-book estimates (books without chapters) use them only when that estimate is switched on.

### D8. Another chapter
The search may find the words in a chapter that is not the matched one. It stops at the nearest place, so the whole text is searched once more before anything is offered; a weak hit, one that stands in a third chapter too, and one within 30 s of the ends of the audio chapter is "not sure". Then the Text tab shows one line, built like the shift suggestion of `add-companion-texts`; "Match this chapter" calls the same correction as the review screen, which also moves later chapters and has Undo. The place that was heard is then stored for the new match. "Not now" is kept in memory for the open player.

### D9. Settings and permission dialogs
The switch is stored on the device (`companion.listening`) and left out of the backup, because permission and language data belong to the device.

| System | Dialogs |
| --- | --- |
| iOS 26 and later | None by the system. Golpo asks once before language data is loaded, if it is missing |
| iOS 16.1 to 18 | Once: "Golpo would like to access Speech Recognition", with our reason |
| Android 13 and later | Once: allow Golpo to record audio, after Golpo has explained why and the listener has said "Continue". Golpo asks before language data is loaded; perhaps the system asks too |
| Android 12 and older | None, no switch |

The question about language data comes at most once for a language that the system says it has but cannot use (a simulator on 2026-12-27, see D1): when the download ends without an error and changes nothing, the switch goes on with the note that this device does not recognise the language, as for any language it does not know. In the iPhone 17 simulator with iOS 27.2 this is always so for English.

Apple writes that the permission process "only applies to speech recognition using SFSpeechRecognizer", and the trial agrees; the owner's iPhone has to confirm it (task 8.4). `NSSpeechRecognitionUsageDescription`, needed because "your app will crash" without it on the old way: "Golpo turns a few seconds of your audiobook into words on this device to find your place in the text. It does not use the microphone." No microphone key on iPhone.

### D9a. Less text in the Text tab (owner, 2026-12-27)
After the first use on an iPhone the owner asked for less text: ear and position move to the top row as icon buttons, colour says the state (grey: no place found yet, accent: found, red: not found), a message does not stay, Undo stays where it is (D9f took it away). Shape and spoken name repeat the state, because colour alone is not enough for everyone. The position button follows the same rule; red there means that this audio chapter has no matching text. In the same use one book ended in "That did not work", which three different causes share; the cause was only in the system log. Hence the requirement "A failure of listening can be explained".

### D9b. The last attempts (LOC-605, 2026-12-27)
Three causes have a message of their own: the audio file cannot be read, the recognition failed (after the second try), the text could not be searched. "That did not work" stays for anything else. A text that cannot be read was "not sure" before.

Settings shows "Last attempts" while the switch is on: the newest 20, each with time, by itself or asked for, result, reason in words, technical cause of each try, Apple's class, kind, codec, sample rate and channels of the audio, the length asked for and read, how long it took and each step of it (waiting for a cancelled attempt, opening, cutting, recognising), size and length of the file, and the number of heard words with their mean confidence. "Copy" puts them on the clipboard with the versions of Golpo and of the system. An automatic run is listed once it reached the recognition; a cancelled one is not listed.

Size and length are rounded to two digits: exact ones could tell which book it is. An attempt has no field for a word, a title, a chapter, a file name, a path or an id. Names that come from the system must have the form of D1, or they are dropped. The list is in memory only: it needs no migration and no rule for backups, and it is gone when the app closes or the switch is turned off. The price is that a failure must be copied before the app is closed.

### D9c. One button instead of two (owner, 2026-12-28)
After trying "Find my place" on the iPhone the owner said: "Since it works so well, there's no need to have the 'Live location' button anymore if this feature is enabled. Just listen and adjust position." So the position button goes while the ear works, and the ear does its job too: a tap turns following on and goes to the estimate at once, then the result corrects it, unless the listener has scrolled since. While the text follows and the estimate is in the comfortable zone, the tap moves nothing. Turning following off is a scroll. The button stays where the ear is greyed out for good (nothing else would bring the text back) and as the red notice of an audio chapter without a text. While the state is still loading, neither the button nor an empty place for it is shown, so nothing flickers. With a question open (language data, permission) or after a refusal the ear can still be tapped, so it still brings the text back.

### D9d. A bar that grows with the reading (owner, 2026-12-28; taken away again by D9e)
The owner: "With listening turned on, you just have estimated location turned on by default. If the user scrolls up and down then, that break. Replace the triangle with a vertical bar that gets longer depending on the speed at which the narrator narrates the text." Asked, the owner chose that the bar "grows as it's read" and stands everywhere, with listening on or off, on iPhone and Android. So the bar goes from the top of the paragraph to the estimated place. The place is still sampled once a second; with it goes the pace of the estimate there times the playback speed, and the marker layer alone goes on from it, one step for about one pixel, so nothing is drawn while the audio stands still. An end that is a little too far down waits for the narrator; a real correction takes 450 ms, up or down. The pace is the estimate's own. A pace of the narrator taken from the found places was tried against the measured windows of the human narrator and left out: with two or more known places it was better in seven of nine predictions (5 instead of 11 words off on average) but worse in two, and all nine lie in the last third of two chapters of one book. With listening on, the text opens at the estimated place even when it was left at a place the listener had scrolled to; with it off, that saved place still wins.

### D9e. No bar beside the text (owner, 2026-12-28)
After trying the bar of D9d the owner said: "Just get rid of the side tracker since we are listening to the audio to find our position." So nothing is drawn beside the text any more, on any device, with listening on or off: no bar, mark, highlight or triangle (D9f adds a short highlight after a tap). The text still follows the audio, and `placeAt` and `viewportFacts` still take the place as a fraction of its block, so auto-scroll still looks after the estimated or heard place inside a long paragraph. The paragraph the place is in keeps the label "Audio is about here" for screen readers. The start gutter of 14 points stays as an empty strip, so the text does not re-wrap or move; without the bar the text sits 14 points further from the start edge than from the end edge, which was judged not worth a change of the margins here. What went with the bar: the painted layer and its growing, the colour and contrast rule, the pace a second and the "at once" flag of the place sent to the reader. `ChapterEstimate.blockPaceAt` in the core was removed with them.

### D9f. The text a tap went to, and no Undo (owner, 2026-12-28)
The owner said: "When the user presses the button to sync audio and text, the text that it syncs to should be highlighted for 3 seconds. Also, get rid of the undo button, it is no longer necessary."

*What.* The ear: the sentence with the last word that agreed, once the place is found. Not at the tap, because the text then goes to the estimate first, which may be wrong. The position button: the estimated paragraph, because an estimate of a sentence would be a claim we cannot keep. Not after a place that Golpo found by itself, not after turning following off, and not after "Match this chapter", whose button is not the one that syncs.

*Which sentence.* `placeOfWord` in the core (`position/word_place.dart`) takes the block and the word: full stops with closing quotes, not after abbreviations, initials and numbers, CJK marks. A sentence of more than 300 characters is cut to the part around the word, from one pause to another. A word that cannot be placed gives the paragraph.

*When.* The 3 seconds start when auto-scroll says that the text rests at the place (`TextAutoScroll.whenArrived`). Lines that are still off the page are scrolled to first, but the place stays inside the zone in which following does not scroll again. With 200 % text a long sentence can therefore begin above the page.

*How.* `ReaderHighlightText` paints behind each paragraph from the paragraph's own line boxes; the reader's text spans are the same with and without it. So nothing wraps anew, no row is built or laid out, and only the marked row is painted while it fades (200 ms). The colour is Golpo's amber at 35 % on the light page and 22 % on the dark one: the accent of the light theme is a dark brown that would leave links too little contrast. It has round corners and another colour than a selection.

*Undo.* It went with the button: `ListeningService.undo`, `canUndo`, and the rule about not listening for 60 s near a place that was taken back. A cancelled run still takes its own point back. The Undo of "Match this chapter" stays, because it undoes a change of the matches.

### D9g. No button: play and pause listen (owner, 2026-12-29)

The owner: "I think its good enough that it no longer needs a dedicated button. Just have it automatically turn on when the user hits play or pause. If this affects older devices, that doesn't matter; they simply won't have this feature." Asked for details, they chose: on from the start and asked once; play brings the text back to the narrator; the sentence is highlighted every time.

- **The ear goes**, with its states and messages. Nothing takes its place in the top row while listening works. Listening starts when the listener plays, when they pause, and when the Text tab is opened, always only while the text is showing. It is one short recognition each time, never a continuous one.
- **Play** turns following on and brings the text to the estimated place at once, wherever the listener had scrolled to. **Pause** never moves a text that was scrolled away. This holds wherever play or pause was pressed: in Golpo, on a headset or in the system's controls.
- **A recognition that a pause started** goes on when the listener plays on, because its window is still true; a second one is not started beside it. Seeking, another book, leaving the app and the screen going off still cancel it.
- **The highlight** of D9f comes for 3 seconds after each play and pause when the place is sure: found just now, or already sure because a point lies within 60 seconds, in which case nothing is recognised. It marks the sentence at the place the audio has reached when the highlight appears, not the one that was heard: on Android the answer takes several seconds while the book plays on. Where the text is scrolled away after a pause, nothing is highlighted. Without a sure place there is no highlight. The end rules of D9f stay.
- **What saves battery stays**: low power mode, a hot device, the limits of time, the sleep timer. There is no longer a way to listen anyway in these cases; the estimate serves.
- **By hand** remains "I'm hearing this" on a paragraph. The last attempts in Settings remain, because they now are the only explanation of a failure.
- **On from the start.** The switch in Settings is on unless the listener has turned it off; a choice made earlier is kept, both ways. The first time the text of a book is shown on a device that can do it, Golpo says in a sentence what it does and the system asks for its permission; on Android the explanation of D6 comes before it. Missing language data is asked for in the same step. After a no to any of these the switch is off and Golpo never asks again by itself; Settings can turn it on. A restored backup does not bring permission with it, so the question comes once on the new device.
- **Devices that cannot do it** are not asked and see nothing about it: the estimate and the position button stay as they are.

As built (LOC-612): "off" is stored when the question appears and "on" after a yes, so leaving it unanswered is a no. Before this version "off" was stored as nothing, like "never touched"; those listeners are asked once. A no to the data of a further language, while listening is already on, counts for that language only (lead, 2026-12-30; LOC-613): Golpo remembers it, does not ask for that language again, and uses the estimate there. Turning the switch off and on in Settings forgets it.

As built (LOC-611): play and pause count after one second, so quick presses listen once, after the last. The first press on play after a longer pause goes back a few seconds; that seek cancels a running recognition and play may start a new one. A near point also counts as sure in low power mode and on a hot device, because nothing is recognised for it. An audio chapter without a matching text is not listened to: only "Find my place" did that. The question about language data (and the permission on iPhone) comes by itself, once, when Golpo would listen and cannot; until it is answered with yes the position button is there. The last attempts also list what kept Golpo from recognising, except what it leaves out to save work. Opening the Text tab moves the text but highlights nothing.

As built (LOC-612):

- *Three states.* The stored switch is `true`, `false` or absent. Before, "off" removed the row, so an installation where nobody ever touched the switch has no row, and neither has one where it was turned on and off again. The two cannot be told apart; both count as not asked and get the question once. "On" is kept.
- *Not asked yet.* Settings shows the switch on, with "Golpo asks you once before it listens". Nothing listens before the answer.
- *Where.* The question stands under the text, like the other questions of the Text tab, not in a dialog. It waits for the text, the app in front, and no dialog or sheet over it. On Android the explanation of D6 is a second step after the yes, so that each step stays short; the system's question and the one about language data follow in the same place.
- *Left without an answer.* The switch is stored as off the moment the question is shown, and as on after a yes. So closing the player or the app is "Not now", and the question never comes back by itself. It stays while the player is open, also after a look at Cover.
- *Yes, but the data did not come.* The switch is on, because the listener wants it; the question about the data comes back in the same place, to try again. In Settings nothing changed: there the switch stays off until the data is there.
- *A further language.* "Not now" to the data of another text's language counts for that language only while listening is on already (LOC-613): it is stored beside the switch, the estimate serves there, listening goes on for the others, and one line says so. Turning the switch off and on in Settings forgets it. A no to the retry question that follows a yes to the data, which did not come, is a no while listening is on, so it counts for that language only too. During Golpo's first question (before the yes) a no still switches listening off. Left without an answer, it is not asked again until the app is started anew.
- *On, but no permission.* A database that the system carried to a new phone says "on" there. The question then comes with the same rules. After Android's "only this time" it comes at the next start of the app; a no ends that too.

### D10. Privacy declarations
- Nothing that was recognised is stored, logged, shown or exported. The attempts of D9b hold counts and technical names only, stay in memory, and leave the app only when the listener copies them.
- iPhone privacy manifest: no change. Speech recognition is not named among the categories on Apple's page about required reason APIs that we could read; `NSPrivacyCollectedDataTypes` stays empty.
- App Store Connect: no "Audio Data". Apple: "Data that is processed only on device is not 'collected'".
- Play Console: not declared as collected; Google says the same of data "only processed locally on the user's device and not sent off device". `RECORD_AUDIO` is among the app's permissions, so the store page lists the microphone; `docs/platform-config.md` has the words for it.

### D11. Tests on devices
`SpeechTranscriber` does not work in the iPhone simulator: forum users report `isAvailable` `false` and no languages (none of them marked as Apple staff). Of `SFSpeechRecognizer` forum users report that it works there with limits. For `DictationTranscriber` we found nothing.

So the journey `listening` has two parts. (1) The whole way with the real app, real file and real cutting, and a fake at the port that answers with the words for the requested time; it proves pause, place, highlight, own points and cancel. (2) The real `support` call, whose answer is printed; if it says `ready` without a permission or download, one real recognition follows, else the journey says "real recognition not available here" and does not count it as passed. The audio is made on the Mac at run time (`say` reading a public domain passage) and never committed. Real recognition with a real narrator is checked by the owner on the iPhone.

What the simulator can do, seen on 2026-12-27 (iPhone 17, iOS 27.2): `SpeechTranscriber` is not available. `DictationTranscriber` reports English as installed, reservation and download end without an error, and there is still no audio format, so no usable model. Real recognition therefore does not run there, and it stays a check for the owner's iPhone (task 8.4).

On Android the first part begins with the app as installed: the switch is there and off (Android 13 and later), and a pause asks nobody. The second part asks the real recogniser. The microphone permission of the test copy is given by hand on the tablet; without it the line says "skipped: permission not granted", and the journey never asks. Only the tablet proves that reading begins within 500 ms, that the microphone stays closed, that the smaller pipe and the silence change no words, and that the cut is at the player's time.

## Sources read on 2026-12-27

- Apple, Speech framework documentation: `SpeechAnalyzer`, `SpeechTranscriber`, `DictationTranscriber`, `AssetInventory`, `SFSpeechRecognizer` (one minute of audio at most, limits per device and day because it is "a network-based service"), `requiresOnDeviceRecognition`, "Asking Permission to Use Speech Recognition".
- Apple, "Describing use of required reason API"; "App privacy details on the App Store".
- Apple Developer Forums, threads 802969, 806765 (users, not Apple); 840302 only through a search summary.
- Google, `SpeechRecognizer` and `RecognizerIntent` reference; Play Console Help 10787469.
- Android source, `core/java/android/speech/RecognitionService.java`, main branch (GitHub mirror).

Not found: a statement by Apple on use in the background or on limits for the on-device way. We never run in the background, and a limit would show as "not available".

## Risks / Trade-offs

- [Human narrators are recognised less well than the synthetic voices of the trial] -> thresholds that prefer "not sure"; the owner's checklist counts hits with a real book.
- [A wrong but sure hit moves the text] -> limits of D4, own points win, the next play or pause, "I'm hearing this", clear.
- [The system unloads language data] -> `support` is asked before each recognition; then the question about language data comes once, for the language of the text.
- [Battery and heat are not measured] -> triggers of D5; the owner's checklist looks at the battery page after an evening.
- [Text and audio are different editions] -> few agreeing words, so "not sure".
- [Another change takes schema version 9 first] -> the storage task takes the next free number.

## Migration Plan

Additive: one new table, one new switch (off until D9g). Removing the feature means removing the switch; the table can stay empty.

## Open Questions

- None. The question about Android's microphone permission was answered on 2026-12-28 (D6).
