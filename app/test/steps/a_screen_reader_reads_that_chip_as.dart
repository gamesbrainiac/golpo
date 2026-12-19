import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a screen reader reads that chip as {'Texts capability'}
///
/// The chip is one node whose label is its spoken form (see CapabilityChip).
/// It is the last step of its scenario, so the screen reader is released.
Future<void> aScreenReaderReadsThatChipAs(
  WidgetTester tester,
  String param1,
) async {
  expect(find.bySemanticsLabel(param1), findsOneWidget, reason: param1);
  releaseScreenReader();
}
