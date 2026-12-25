@Tags(['playback-background'])
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  group('mediaSessionTitle', () {
    test('passes an ordinary title through, trimmed', () {
      expect(mediaSessionTitle('  Dracula '), 'Dracula');
    });

    test('passes Bengali and right-to-left titles through unmodified', () {
      const bengali = 'পথের পাঁচালী';
      const arabic = 'ألف ليلة وليلة';
      const hebrew = 'שלום עליכם';
      const marked = '\u200Fمرحبا\u200F';
      expect(mediaSessionTitle(bengali), bengali);
      expect(mediaSessionTitle(arabic), arabic);
      expect(mediaSessionTitle(hebrew), hebrew);
      expect(mediaSessionTitle(marked), marked);
    });

    test('a missing, blank or file-name-only title reads Untitled book', () {
      for (final raw in [
        null,
        '',
        '   ',
        'chapter01.mp3',
        'Track_07.M4B',
        '/storage/emulated/0/Books/x.m4b',
        r'C:\Books\x.mp3',
        'https://example.org/a/b.mp3',
        'content://media/external/audio/42',
        'my-plugin-id://book/7',
      ]) {
        expect(mediaSessionTitle(raw), 'Untitled book', reason: '$raw');
      }
    });

    test('a title with spaces or a dot inside is not a file name', () {
      expect(mediaSessionTitle('Part 1.5 of Dracula'), 'Part 1.5 of Dracula');
      expect(mediaSessionTitle('Mr. Mp3 Goes West'), 'Mr. Mp3 Goes West');
    });

    test('a long title is cut with an ellipsis', () {
      final cut = mediaSessionTitle('x' * 500);
      expect(cut.length, PlaybackLimits.mediaSessionTextLimit + 1);
      expect(cut, endsWith('…'));
    });

    test('a cut never splits an emoji or a Bengali conjunct', () {
      const limit = PlaybackLimits.mediaSessionTextLimit;
      final emoji = '${'a' * (limit - 1)}😀 tail';
      expect(mediaSessionTitle(emoji), '${'a' * (limit - 1)}…');
      // "ক্ষ" is ক + virama + ষ; the cut falls after the virama.
      final conjunct = '${'a' * (limit - 2)}ক্ষ tail';
      final cut = mediaSessionTitle(conjunct);
      expect(cut, '${'a' * (limit - 2)}…');
      expect(cut.codeUnits.every((u) => u < 0xD800 || u > 0xDFFF), isTrue);
    });
  });

  group('mediaSessionSpokenSummary', () {
    MediaSessionState state({bool playing = true}) => MediaSessionState(
      processing: MediaSessionProcessing.ready,
      playing: playing,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      speed: 1,
      updateTime: DateTime.utc(2026),
    );

    test('title, chapter, author and play state in one sentence', () {
      const item = MediaSessionItem(
        id: 'b',
        title: 'Dracula',
        artist: 'Bram Stoker',
        duration: Duration(minutes: 10),
        chapterIndex: 2,
        chapterCount: 5,
      );
      expect(
        mediaSessionSpokenSummary(item, state()),
        'Dracula, Chapter 3, by Bram Stoker, playing',
      );
      expect(
        mediaSessionSpokenSummary(item, state(playing: false)),
        'Dracula, Chapter 3, by Bram Stoker, paused',
      );
    });

    test(
      'leaves out the chapter of a single-file book and a missing author',
      () {
        const item = MediaSessionItem(
          id: 'b',
          title: 'Untitled book',
          duration: Duration(hours: 1),
        );
        expect(
          mediaSessionSpokenSummary(item, state()),
          'Untitled book, playing',
        );
      },
    );
  });
}
