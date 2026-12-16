import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the full-screen player is shown
Future<void> theFullscreenPlayerIsShown(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
}
