# Design

## The trial (2027-01-01, Galaxy Tab S8 class, Android 16)

| | Kokoro as made (fp32) | 8 bit file | Voice of the device (Google) |
| --- | --- | --- | --- |
| Size | 325.5 MB | 92.4 MB | none |
| Work for a second of speech, 4 threads | 0.55 to 0.72 s | 0.92 s | 0.08 s |
| The same, 2 threads | 1.08 s: cannot keep up | not measured | |
| First sentence ready | 3.2 s after 1.2 s of loading | 4.6 s | 1.6 s |
| Memory of the app at most | 689 MB | 514 MB | |

Two other small files gave damaged speech on Android. Nothing was measured on an iPhone or a phone. The battery use is not known.

## Decisions

### D1. One port, two voices
`ReadAloud` in `golpo_core` keeps its rules and asks a `SystemVoice`. The natural voice is a second implementation of that port; a small chooser in front of both decides. The Recap tab does not know which one speaks.

### D2. When which voice speaks
The natural voice, when all of this holds: it is chosen (the default), it is downloaded, the text is in English, the device has at least 4 GB of memory and a 64 bit processor, and it kept up so far. In every other case the voice of the device, without a question in the middle of reading. "Kept up" is measured on real sentences, not guessed from the model of the device: when making a sentence takes more than 85 % of its length twice in a row, the reading goes on with the voice of the device from the next sentence, and Golpo says so once and remembers it until the listener chooses the natural voice again.

### D3. Kokoro, the unchanged file
`model.onnx` (fp32) of `onnx-community/Kokoro-82M-v1.0-ONNX` at revision `1939ad2a8e416c0acfeecc08a694d14ef25f2231`, SHA-256 `8fbea51ea711f2af382e88c833d9e288c6dc82ce5e98421ea61c058ce21a34cb`, and a few English voices of the same revision as plain numbers. Downloaded with the code of the speech data (`follow-the-audio` D2): question, size, source, Wi-Fi rule, hash before use, removal, held back from backups. Never a pickle file.

### D4. ONNX Runtime 1.28.0
Later Android packages bring telemetry, a start-up provider and the INTERNET permission. 1.28.0 is the last without; a later one only when built without them. Pinned by hash on both platforms. The task looks at a build with only the operators Kokoro needs if the app grows by more than 10 MB.

### D5. From text to sounds, from clean sources only
Kokoro wants speech sounds, not letters. What the trial used cannot ship: the dictionary of misaki has no stated origin, its small network learned partly from espeak-ng, and espeak-ng is GPL. So: CMUdict (BSD, pinned commit) turned into Kokoro's signs, rules for endings, numbers, dates and abbreviations, and for words in no dictionary letter-to-sound rules or a small network trained by us on CMUdict alone. American English first; British voices only if the sounds can be derived well. Names are what summaries are full of: they are measured separately.

### D6. Reading
Sentence by sentence: the next one is made while the present one plays, at most three ahead. Loudness as the voice of the device, 24 kHz, in the app's audio session, with a short pause between sentences. Stop is silent at once, also in the middle of making a sentence. The model leaves the memory one minute after the last reading and at once when the system says memory is short. Making maps (`follow-the-audio`) pauses meanwhile. On Android reading ends when the app is left, as today; on iPhone it goes on with the screen locked.

### D7. What the listener sees
The first "Read aloud" with an English summary asks once: size, source, "Download" and "Use this device's voice". Until the download is done the voice of the device reads, without waiting. Settings, "AI summaries", "Reading aloud": the voice (a few natural ones with a sample, "This device's voice"), the state of the download, "Remove". No technical words.

### D8. Privacy and licences
Summaries are private: no piece of one in logs, file names or crash texts. Kokoro's weights and voices are Apache 2.0 according to the model card only; the card asks for credit of Koniwa (CC BY 3.0) and SIWIS (CC BY 4.0) and says that part of the training sound was made with closed voices of large providers, whose terms may forbid that. The owner is told before the first public release. ONNX Runtime is MIT, CMUdict BSD.

## Risks

- **The model's training sound** (D8): a question of rights that code cannot settle. The voice is a download and can be taken out without touching the rest.
- **Names sound wrong** more often than with espeak-ng (4 of 29 in the trial).
- **Weak devices:** the fallback covers them; the limit of 85 % is a guess until phones are measured.
- **Heat and battery** on long readings are not measured.
