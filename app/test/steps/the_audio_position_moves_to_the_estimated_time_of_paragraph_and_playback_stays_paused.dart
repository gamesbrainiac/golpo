import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/auto_scroll_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: the audio position moves to the estimated time of paragraph {50} and playback stays paused
///
/// The move went through the engine's position API (the port records it), to
/// the time the stores' own estimate gives the paragraph; nothing played.
Future<void>
theAudioPositionMovesToTheEstimatedTimeOfParagraphAndPlaybackStaysPaused(
  WidgetTester tester,
  num paragraph,
) async {
  final f = followScenario;
  final chapter = f.audioChapter!;
  final index = await f.indexed.wordIndex();
  final estimate = await driven(
    tester,
    () => ChapterEstimateSource(f.db!).estimate(
      bookId: 'book-1',
      audioChapter: chapter,
      index: index,
      origin: AudioChapterOrigin.metadata,
      durationMs: f.durationMs,
      textChapter: chapter,
    ),
  );
  final ms = estimate.msOfBlock(chapter, paragraph.toInt() - 1);
  expect(ms, greaterThan(0));
  expect(f.paragraphPort.seeks, [(chapter, ms)]);
  expect(f.positionMs, ms);
  expect(f.playing, isFalse);
}
