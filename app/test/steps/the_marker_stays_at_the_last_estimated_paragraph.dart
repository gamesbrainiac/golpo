import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the marker stays at the last estimated paragraph
Future<void> theMarkerStaysAtTheLastEstimatedParagraph(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.markedBlock, isNotNull);
  expect(f.markerBlock(tester), f.markedBlock);
  expect(f.controller.location, f.marked);
}
