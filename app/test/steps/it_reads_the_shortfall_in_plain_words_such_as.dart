import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_a11y_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it reads the shortfall in plain words, such as {'Needs 1.2 gigabytes more'}
///
/// The row's sentence has the need with its unit spelled out, and no
/// abbreviation a screen reader would spell letter by letter.
Future<void> itReadsTheShortfallInPlainWordsSuchAs(
  WidgetTester tester,
  String param1,
) async {
  final spoken = spokenWithValue(playerScenario.focusedNode!);
  expect(spoken, contains(param1.replaceFirst(RegExp(r' more$'), '')));
  expect(spoken, isNot(matches(RegExp(r'\b(B|KB|MB|GB)\b'))));
  releaseScreenReader();
}
