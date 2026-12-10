import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the layout is measured
///
/// Opens the player, with the semantics tree on, for the Then step to measure.
Future<void> theLayoutIsMeasured(WidgetTester tester) async {
  ensureScreenReader(tester);
  await ensurePlayerOpen(tester);
}
