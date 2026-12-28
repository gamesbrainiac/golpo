import 'package:flutter_test/flutter_test.dart';

import '../support/estimate_a11y_harness.dart';

/// Usage: a screen reader focuses the estimated paragraph
///
/// The marker is decorative; a screen reader finds the paragraph the audio is
/// estimated to be in (task TXT-324), which carries its label.
Future<void> aScreenReaderFocusesTheEstimatedParagraph(
  WidgetTester tester,
) async {
  final s = await openEstimateA11y(tester);
  await s.rig.tick(tester, 2);
  expect(markerNodes(tester), hasLength(1));
}
