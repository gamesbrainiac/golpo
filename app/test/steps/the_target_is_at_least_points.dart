import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the target is at least {44} points
///
/// The size, in logical points, of the node the screen reader focused.
Future<void> theTargetIsAtLeastPoints(WidgetTester tester, num param1) async {
  final node = playerScenario.focusedNode;
  if (node == null) {
    throw UnimplementedError('the target is at least $param1 points');
  }
  final size = node.rect.size;
  expect(size.width, greaterThanOrEqualTo(param1));
  expect(size.height, greaterThanOrEqualTo(param1));
}
