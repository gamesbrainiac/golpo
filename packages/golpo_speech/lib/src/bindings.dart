/// The functions of native/golpo_speech.h, one to one; test/library_test.dart compares the two. Only
/// `native_word_recogniser.dart` uses them.
@DefaultAsset('package:golpo_speech/src/bindings.dart')
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// `GOLPO_SPEECH_API_VERSION` of the header these functions were written from.
const speechApiVersion = 1;

/// `GOLPO_SPEECH_WORDS`; the failures are negative (`failureOf`).
const speechWords = 1;

/// `golpo_speech`.
final class Speech extends Opaque {}

/// `golpo_speech_recording`.
final class SpeechRecording extends Opaque {}

/// `golpo_speech_word`.
final class SpeechWord extends Struct {
  /// UTF-8, [textLength] bytes.
  external Pointer<Utf8> text;

  /// In bytes.
  @Uint32()
  external int textLength;

  /// 1 or 0.
  @Uint32()
  external int isFinal;

  /// From the first sample.
  @Int64()
  external int startMs;

  /// From the first sample.
  @Int64()
  external int endMs;
}

/// `golpo_speech_api_version`.
@Native<Int32 Function()>(symbol: 'golpo_speech_api_version')
external int speechVersion();

/// `golpo_speech_open`.
@Native<
  Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Uint32, Pointer<Pointer<Speech>>)
>(symbol: 'golpo_speech_open')
external int speechOpen(
  Pointer<Utf8> recogniser,
  Pointer<Utf8> voiceDetector,
  int threads,
  Pointer<Pointer<Speech>> out,
);

/// `golpo_speech_set_threads`.
@Native<Int32 Function(Pointer<Speech>, Uint32)>(
  symbol: 'golpo_speech_set_threads',
)
external int speechSetThreads(Pointer<Speech> speech, int threads);

/// `golpo_speech_close`.
@Native<Int32 Function(Pointer<Speech>)>(symbol: 'golpo_speech_close')
external int speechClose(Pointer<Speech> speech);

/// `golpo_speech_start`.
@Native<
  Int32 Function(
    Pointer<Speech>,
    Pointer<Utf8>,
    Pointer<Pointer<SpeechRecording>>,
  )
>(symbol: 'golpo_speech_start')
external int speechStart(
  Pointer<Speech> speech,
  Pointer<Utf8> language,
  Pointer<Pointer<SpeechRecording>> out,
);

/// `golpo_speech_push`.
@Native<Int32 Function(Pointer<SpeechRecording>, Pointer<Float>, Size)>(
  symbol: 'golpo_speech_push',
)
external int speechPush(
  Pointer<SpeechRecording> recording,
  Pointer<Float> samples,
  int count,
);

/// `golpo_speech_finish`.
@Native<Int32 Function(Pointer<SpeechRecording>)>(symbol: 'golpo_speech_finish')
external int speechFinish(Pointer<SpeechRecording> recording);

/// `golpo_speech_next`.
@Native<
  Int32 Function(
    Pointer<SpeechRecording>,
    Pointer<Pointer<SpeechWord>>,
    Pointer<Size>,
  )
>(symbol: 'golpo_speech_next')
external int speechNext(
  Pointer<SpeechRecording> recording,
  Pointer<Pointer<SpeechWord>> words,
  Pointer<Size> count,
);

/// `golpo_speech_position`.
@Native<Int32 Function(Pointer<SpeechRecording>, Pointer<Int64>)>(
  symbol: 'golpo_speech_position',
)
external int speechPosition(
  Pointer<SpeechRecording> recording,
  Pointer<Int64> milliseconds,
);

/// `golpo_speech_end`.
@Native<Int32 Function(Pointer<SpeechRecording>)>(symbol: 'golpo_speech_end')
external int speechEnd(Pointer<SpeechRecording> recording);
