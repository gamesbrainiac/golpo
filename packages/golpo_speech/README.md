# golpo_speech

Speech recognition on the device: [TinyASR](https://github.com/dkaraush/tinyasr) behind a small C interface, and the
`WordRecogniser` port of `golpo_core` over it. Decisions: `openspec/changes/follow-the-audio/design.md`, D1.

| Where | What |
| --- | --- |
| `native/tinyasr/` | the vendored source, unchanged; `VERSION` says which commit |
| `native/golpo_speech.h` | the contract of the C interface |
| `native/shim/lib.rs` | its implementation, in Rust |
| `hook/` | the build, for Android, iPhone and `dart test` alike |
| `lib/` | `NativeWordRecogniser`, the only thing that the app uses |
| `tool/` | fetching another commit, and the check of a built library |

The build needs the pinned Rust (`make setup`). Without it app builds stop with a sentence, and the tests of the library skip.

The tests that recognise speech also need the unpacked speech data, which no test downloads: put `en-ru-uk.tzf` and
`silero_vad.onnx` into `~/.cache/golpo/speech-data`, or name their folder in `GOLPO_SPEECH_DATA`.
