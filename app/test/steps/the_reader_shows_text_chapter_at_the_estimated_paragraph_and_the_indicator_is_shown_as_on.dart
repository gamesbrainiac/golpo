import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader shows text chapter {4} at the estimated paragraph and the indicator is shown as on
Future<void>
theReaderShowsTextChapterAtTheEstimatedParagraphAndTheIndicatorIsShownAsOn(
  WidgetTester tester,
  num param1,
) async {
  final f = followScenario;
  final index = param1.toInt() - 1;
  expect(f.title(tester), 'Title $index');
  // No estimate exists yet: the estimated paragraph is the chapter start.
  expect(f.controller.location!.chapterIndex, index);
  expect(f.controller.location!.blockIndex, 0);
  expect(followIndicatorText(tester), 'Following the audio chapter, on');
}
