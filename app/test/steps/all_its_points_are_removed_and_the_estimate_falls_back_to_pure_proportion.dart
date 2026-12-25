import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/auto_scroll_harness.dart';
import '../support/clear_corrections_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: all its points are removed and the estimate falls back to pure proportion
Future<void> allItsPointsAreRemovedAndTheEstimateFallsBackToPureProportion(
  WidgetTester tester,
) async {
  final f = clearRig;
  for (final audio in [1, 2]) {
    expect(await storedPoints(tester, f, audio), isEmpty);
  }
  final index = await f.indexed.wordIndex();
  final estimate = await driven(
    tester,
    () => ChapterEstimateSource(f.db!).estimate(
      bookId: 'book-1',
      audioChapter: 1,
      index: index,
      origin: AudioChapterOrigin.metadata,
      durationMs: 40 * minuteMs,
      textChapter: 1,
    ),
  );
  expect(estimate.points, 0);
  // The marker is where the plain proportion puts it.
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
}
