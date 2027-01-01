# Proposal

## Why

Today the place in the text is an estimate that is corrected when the listener presses play or pause. The owner, 2026-12-31: "I would [like] the app to have the ability to follow the audio. However, I don't want to do this on the fly", and asked for maps between audio and text that can be made while charging. A trial app measured three ways on the owner's tablet. On 2027-01-01 the owner chose to build the best one, TinyASR: "Implement it."

## What Changes

- **A map for a book:** a small speech recogniser inside the app writes down what the narrator says, with a time for every word. Golpo compares the words with the linked text and keeps which word is spoken when.
- **The Text tab follows the audio** sentence by sentence where a map exists, and a place in the text leads to the exact time.
- **Maps are made by themselves while charging**, and at once on request, also on battery.
- **Missing passages are known:** Golpo says when the narrator reads something the text does not have, in place of showing a wrong sentence.
- **The speech data of a language is downloaded once**, after a question.
- **New code dependency:** the TinyASR library (Rust, Apache 2.0), built from a pinned source.

## Capabilities

### New Capabilities

- `follow-the-audio`: speech data, making and keeping maps, and following in the Text tab.

### Modified Capabilities

None. Finding the place by listening (`locate-by-listening`) and the estimate (`chapter-matching`) stay as they are for chapters without a map.

## Out of scope

- Natural voices for reading aloud (Kokoro): waits for the owner's ear and clean sources.
- Work after the system has closed the app: a later task, after the overnight tests.
- Languages other than English in the first version.
- Sending audio, words or maps anywhere.

## Impact

- New native code on Android and iOS and a Rust toolchain in the build, also on the hosted build.
- One new table (schema 13). Maps are not part of a library backup: they can be made again.
- About 33 MB download for English; about 450 MB of memory while a map is made.
