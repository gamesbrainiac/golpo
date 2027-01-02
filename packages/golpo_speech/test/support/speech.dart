import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_speech/golpo_speech.dart';
import 'package:path/path.dart' as p;

/// Why tests of the library itself cannot run here; null when they can.
final String? noLibrary = const NativeWordRecogniser().isSupported
    ? null
    : 'no library on this computer: Rust is not installed (make setup), or '
          'this computer is neither an Apple silicon Mac nor Intel Linux';

/// Where a developer's machine keeps the unpacked speech data for these tests: GOLPO_SPEECH_DATA, or the cache of the project.
/// Golpo never fetches it for a test.
final _folder =
    Platform.environment['GOLPO_SPEECH_DATA'] ??
    p.join(Platform.environment['HOME'] ?? '', '.cache/golpo/speech-data');

/// The speech data for English, Russian and Ukrainian, as the tests expect it.
final speechData = SpeechDataFiles(
  recogniser: p.join(_folder, 'en-ru-uk.tzf'),
  voiceDetector: p.join(_folder, 'silero_vad.onnx'),
);

// The unpacked files of design D2.
const _sums = {
  'en-ru-uk.tzf':
      '78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69',
  'silero_vad.onnx':
      'f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31',
};

/// Why tests that recognise speech cannot run here; null when they can.
final String? noSpeechData = noLibrary ?? _dataProblem();

String? _dataProblem() {
  for (final MapEntry(key: name, value: sum) in _sums.entries) {
    final file = File(p.join(_folder, name));
    if (!file.existsSync()) {
      return 'no speech data on this computer: put en-ru-uk.tzf and '
          'silero_vad.onnx (unpacked, follow-the-audio D2) into '
          '~/.cache/golpo/speech-data or name their folder in '
          'GOLPO_SPEECH_DATA';
    }
    if ('${sha256.convert(file.readAsBytesSync())}' != sum) {
      return 'the speech data on this computer is not the expected one ($name)';
    }
  }
  return null;
}

/// The sentence of test/fixtures, as samples for the recogniser.
Float32List sentence() {
  final bytes = File('test/fixtures/dracula_sentence.wav').existsSync()
      ? File('test/fixtures/dracula_sentence.wav').readAsBytesSync()
      : File('packages/golpo_speech/test/fixtures/dracula_sentence.wav')
            .readAsBytesSync();
  // A plain header of 44 bytes, then 16-bit samples.
  final data = ByteData.sublistView(bytes, 44);
  return Float32List.fromList([
    for (var i = 0; i + 1 < data.lengthInBytes; i += 2)
      data.getInt16(i, Endian.little) / 32768,
  ]);
}

/// What the narrator says in [sentence].
const sentenceText =
    'Budapest seems a wonderful place, from the glimpse which I got of it '
    'from the train, and the little I could walk through the streets.';
