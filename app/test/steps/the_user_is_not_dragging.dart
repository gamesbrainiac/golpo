import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user is not dragging
Future<void> theUserIsNotDragging(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  expect(playerScenario.scrubDrag, isNull);
}
