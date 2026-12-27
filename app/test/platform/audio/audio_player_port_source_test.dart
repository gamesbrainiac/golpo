// How a playable file's location becomes a just_audio source (add-library
// design L6): a linked document URI is opened as a URI, not as a file.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:just_audio/just_audio.dart';

void main() {
  test('a content URI becomes a URI source', () {
    final source = JustAudioPlayerPort.sourceFor(
      'content://com.android.providers/document/story.m4b',
    );
    expect(source, isA<UriAudioSource>());
    expect(
      (source as UriAudioSource).uri.toString(),
      'content://com.android.providers/document/story.m4b',
    );
  });

  test('a path stays a file source', () {
    expect(
      JustAudioPlayerPort.sourceFor('/books/a.mp3'),
      isA<UriAudioSource>(),
    );
    expect(
      (JustAudioPlayerPort.sourceFor(
        '/books/a.mp3',
      ) as UriAudioSource).uri.scheme,
      'file',
    );
  });

  group('precise timing', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    bool precise(String location) {
      final source = JustAudioPlayerPort.sourceFor(location);
      return (source as ProgressiveAudioSource)
              .options
              ?.darwinAssetOptions
              ?.preferPreciseDurationAndTiming ??
          false;
    }

    // Own copies and finished downloads are paths; a linked file is one by the
    // time it gets here (linked_files_player_test.dart).
    test('on iPhone for every file on the device', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(precise('/books/Part 1.mp3'), isTrue);
      expect(precise('file:///books/Part%201.mp3'), isTrue);
      expect(
        (JustAudioPlayerPort.sourceFor(
          'file:///books/Part%201.mp3',
        ) as UriAudioSource).uri.toFilePath(),
        '/books/Part 1.mp3',
      );
    });

    test('never for a stream', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(precise('https://example.org/sample.mp3'), isFalse);
      expect(precise('http://127.0.0.1:8080/a.mp3'), isFalse);
    });

    test('Android keeps its sources as they were', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(precise('/books/a.mp3'), isFalse);
      expect(precise('https://example.org/sample.mp3'), isFalse);
    });
  });
}
