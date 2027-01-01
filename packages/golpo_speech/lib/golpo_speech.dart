/// Speech recognition on the device: TinyASR behind golpo_core's `WordRecogniser` (change follow-the-audio, design D1). The
/// rest of the app knows that port and nothing of this package but [NativeWordRecogniser].
library;

export 'src/native_word_recogniser.dart' show NativeWordRecogniser;
