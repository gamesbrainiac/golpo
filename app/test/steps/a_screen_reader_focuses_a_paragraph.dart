import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: a screen reader focuses a paragraph
///
/// A reader with an estimate and a screen reader on; the paragraph the
/// audio is in is the one the next step looks at (task TXT-324).
Future<void> aScreenReaderFocusesAParagraph(WidgetTester tester) async {
  final s = await openEstimateA11y(tester);
  await s.rig.tick(tester, 2);
  expect(markerNodes(tester), hasLength(1));
}
