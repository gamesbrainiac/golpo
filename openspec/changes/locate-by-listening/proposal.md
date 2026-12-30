# Proposal

## Why

The Text tab shows only an estimate of where the narrator is: the share of the chapter's words that matches the share of its time. A spoken introduction, a slow reader or a long pause moves it off, and today only the listener can correct it ("I'm hearing this").

The owner decided on 2026-12-27 (`openspec/config.yaml`): "Build the feature to get the position of the audio using audio recognition and then a text search. Use the local capabilities of the device to do so, such that nothing extra needs to be shipped. Make this an optional feature that the user can toggle in settings.. Allow the position to be re-calibrated on pause. Reduce the load on the device as much as possible. Make sure to test it out on the smoke test, and I will test it out myself on iPhone." This replaces the earlier decision against speech recognition.

## What Changes

- **A switch in Settings, "Find the place by listening", on unless the listener turns it off (owner, 2026-12-29).** Golpo asks once, when the text of a book is first shown, and listens only after a yes. The switch says in plain words what happens and that the audio stays on the device. Where the device cannot do it, it says why and what helps.
- **When the listener plays or pauses with the Text tab showing, and when the Text tab is opened**, Golpo takes the 15 seconds of the book before the current position from the book's own file, has the system turn them into words on the device, and searches the companion text for them.
- **A sure hit becomes an automatic correction point.** It bends the existing estimate as the listener's own points do. The listener's own points always win. An unsure result changes nothing.
- **No button while it works.** Play brings the text back to the audio, so the position button is not shown while listening works. Nothing is drawn beside the text, and after play and pause the sentence the audio is at is highlighted for 3 seconds when the place is sure. A found place has no Undo; only "Match this chapter" has one.
- **A sure hit in another chapter than the matched one is only suggested.** No chapter match changes by itself.
- **Small load**: one recognition at a time, about 15 seconds of audio, never continuous, never in the background, not in low power mode or on a hot device unless asked, and not where a point is already near.
- **iPhone first, then Android 13 and later.** Android asks for the microphone permission even for a file; the owner agreed to that on 2026-12-28, with an explanation before the question and two safeguards against the microphone (design D6).
- `add-companion-texts` no longer says that speech recognition is ruled out.

Out of scope:
- A speech model or recognition library inside the app, any server recognition, and the microphone as a source.
- Highlighting words or sentences along with the narration, and continuous following by listening.
- Listening ahead of time through a whole chapter or book.
- Changing a chapter match without the listener's yes.
- Keeping, showing or exporting what was recognised.
- Books without a companion text.

## Capabilities

### New Capabilities

- `locate-by-listening`: when Golpo listens, what it takes, how a result becomes a place in the text, the switch, permissions and language data, the states in the Text tab, storage, privacy and accessibility.

### Modified Capabilities

None as a delta. The sentences in `add-companion-texts` (proposal, design D16, `chapter-matching`) that ruled out every kind of speech recognition are corrected in place with this change, because that change is not archived yet. In the same way its requirements "Turning follow back on", "Margin marker and follow indicator", "Leaving follow mode", "Text tab follows the audio chapter" and "Accessibility of the estimate" now name the exception: while listening works, the position button is not shown and play brings the text back.

## Impact

- `packages/golpo_core/lib/src/companion/listening/` (search, decision when to listen, service), `position/` (automatic points in the estimate), schema version 9.
- `app/lib/platform/listening/`, `app/ios/Runner/Listening/`, `app/android/app/src/main/kotlin/me/nafiulis/golpo/listening/`.
- `app/lib/features/settings/`, `app/lib/features/player/text/`.
- `Info.plist` gets `NSSpeechRecognitionUsageDescription`. The privacy manifest does not change. The Android manifest gets `RECORD_AUDIO`, after the owner's yes of 2026-12-28.
- `make e2e-ios` and `make e2e-android` get a journey `listening`.
- No new dependency; nothing is added to the app's download except code.
