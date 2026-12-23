import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the reader scrolls so the estimated paragraph stays in view and no sentence or word is highlighted
Future<void>
theReaderScrollsSoTheEstimatedParagraphStaysInViewAndNoSentenceOrWordIsHighlighted(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.scrollsSoFar, greaterThanOrEqualTo(1));
  expect(f.controller.location, isNot(f.marked));
  // Ten minutes in: paragraph 11 of the chapter (one a minute, one before).
  final text = f.audioChapter!;
  expect(f.markerBlock(tester), f.global(text, f.estimatedBlock));
  expect(f.markerFraction(tester), inInclusiveRange(0.0, 1.0));
  expectNoHighlight(tester);
}
