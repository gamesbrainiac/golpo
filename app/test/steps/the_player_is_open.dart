import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the player is open
Future<void> thePlayerIsOpen(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
}
