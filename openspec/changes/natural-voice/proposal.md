# Proposal

## Why

Golpo reads summaries aloud with the voice of the device (`add-book-summaries` D10). The owner heard Kokoro, a natural voice that runs on the device, in a trial app and compared both on the same text, 2027-01-02: "It is so much better that its not even close. Have it as the default option", with a simpler option for weak devices.

## What Changes

- **Summaries are read with a natural voice by default**, made on the device by Kokoro-82M.
- **The voice of the device stays** for weak devices, for languages the natural voice does not speak, until the download is done, and for whoever prefers it.
- **The voice is downloaded once**, after a question that names its size (about 330 MB).
- **New dependency:** ONNX Runtime, pinned to a version without telemetry.

## Capabilities

### New Capabilities

- `natural-voice`: the download, the choice of the voice, reading and the fallback.

### Modified Capabilities

None. When reading pauses the book, what stops it and what a headset or a call does stay as in `book-summaries`.

## Out of scope

- Reading whole books or texts aloud.
- Languages other than English with the natural voice.
- Sending any text anywhere: everything happens on the device.

## Impact

- New native code and a larger app; the increase is measured in task 1.2.
- About 330 MB on the device after the download and about 700 MB of memory while reading.
- New licences on the About page.
