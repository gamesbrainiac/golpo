import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';

import '../support/auto_scroll_harness.dart';
import '../support/chrome_harness.dart' show titledChapters;
import '../support/reader_highlight_checks.dart';

/// Usage: the estimated paragraph is highlighted, and {3} seconds later it is not
Future<void> theEstimatedParagraphIsHighlightedAndSecondsLaterItIsNot(
  WidgetTester tester,
  num param1,
) async {
  final f = followScenario;
  final marked = f.controller.highlightListenable.value!;
  expect((marked.chapter, marked.block), (1, f.estimatedBlock));
  final paragraph = titledChapters(
    6,
  )[1].blocks[f.estimatedBlock].plainText.trim();
  expect(markedText(tester), paragraph);
  expect(readerHighlightTime, Duration(seconds: param1.toInt()));
  await tester.pump(const Duration(milliseconds: 2800));
  expect(markedText(tester), paragraph);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(readerHighlightFade);
  expect(markedText(tester), isNull);
}
