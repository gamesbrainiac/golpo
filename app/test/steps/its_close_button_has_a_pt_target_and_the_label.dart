import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';

import '../support/player_ui_harness.dart';

/// Usage: its close button has a {44} pt target and the label {'Cancel sign-in'}
///
/// Releases the screen reader: it ends the scenario.
Future<void> itsCloseButtonHasAPtTargetAndTheLabel(
  WidgetTester tester,
  num points,
  String label,
) async {
  expect(tester.getSemantics(find.byKey(signInCloseKey)).label, label);
  final size = tester.getSize(find.byKey(signInCloseKey));
  expect(size.width, greaterThanOrEqualTo(points));
  expect(size.height, greaterThanOrEqualTo(points));
  releaseScreenReader();
}
