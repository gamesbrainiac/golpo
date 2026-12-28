import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the reader scrolls to the estimated paragraph and auto-scroll resumes
Future<void> theReaderScrollsToTheEstimatedParagraphAndAutoscrollResumes(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.indicatorText(tester), 'Estimated position, on');
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
  expect(f.markerFraction(tester), closeTo(0.3, 0.15));
  final scrolls = f.scrollsSoFar;
  await f.advance(tester, const Duration(minutes: 4));
  expect(f.scrollsSoFar, greaterThan(scrolls), reason: 'auto-scroll resumed');
  expect(f.markerBlock(tester), isNotNull);
}
