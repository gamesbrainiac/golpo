import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: nothing is drawn in the margin beside it and the paragraph text is not highlighted
Future<void>
nothingIsDrawnInTheMarginBesideItAndTheParagraphTextIsNotHighlighted(
  WidgetTester tester,
) async {
  final f = followScenario;
  expect(f.markerBlock(tester), f.global(1, f.estimatedBlock));
  expectNothingBesideText(tester);
  expectNoHighlight(tester);
}
