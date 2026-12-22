import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the fix action has a target of at least {44} points
Future<void> theFixActionHasATargetOfAtLeastPoints(
  WidgetTester tester,
  num param1,
) async {
  final size = playerScenario.focusedNode!.rect.size;
  expect(size.width, greaterThanOrEqualTo(param1));
  expect(size.height, greaterThanOrEqualTo(param1));
}
