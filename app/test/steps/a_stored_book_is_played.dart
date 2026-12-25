import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a stored book is played
Future<void> aStoredBookIsPlayed(WidgetTester tester) async {
  // Tapping the book in the library loads and plays it; the player opens.
  await ensurePlayerOpen(tester);
  await settlePlayer(tester);
}
