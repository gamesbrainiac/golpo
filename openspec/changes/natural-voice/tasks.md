# Tasks

## 1. The parts

- [ ] 1.1 From text to speech sounds after D5: CMUdict from a pinned commit in a small form, endings, numbers, dates, abbreviations, unknown words and names; measured against the trial's dictionary on ordinary words and on a list of names from public-domain books (verify: `cd packages/golpo_core && fvm dart test test/speech_sounds`, sound files of ten sentences for the owner's ear; model: opus; depends: none)
- [ ] 1.2 (security review) ONNX Runtime and Kokoro in the build after D3 and D4: both platforms, from sounds to samples behind a Dart port with a fake, threads, stop, memory given back, app size before and after (verify: a sentence made on the emulator and on an iPhone simulator is the same as on the Mac, `make check-play-services`, `make build-check`; model: opus; depends: none)
- [ ] 1.3 The download of the natural voice with the code of the speech data, made general without a second copy (verify: `cd app && fvm flutter test test/features/companion_text/speech_data` and the same for the voice; model: opus; depends: none)

## 2. Reading

- [ ] 2.1 The natural voice behind the port of `ReadAloud`, the chooser and the fallback after D1, D2 and D6 (verify: tests with a fake clock for every scenario of "The natural voice is the default", "A weak device falls back" and "Reading stops at once"; model: opus; depends: 1.1, 1.2, 1.3)
- [ ] 2.2 Question, choice of the voice, samples and messages after D7 (verify: `cd app && fvm flutter test test/features/settings test/features/player/recap`, goldens looked at; model: opus; depends: 2.1)
- [ ] 2.3 Guide, licences, privacy texts, what's new and the landing page (verify: `make check-docs`; model: sonnet; depends: 2.2)

## 3. On devices

- [ ] 3.1 Tablet, a phone and an iPhone: keeps up, memory, heat, battery; then the limits of D2 are set (verify: figures in docs/device-tests.md; model: opus; depends: 2.2)
