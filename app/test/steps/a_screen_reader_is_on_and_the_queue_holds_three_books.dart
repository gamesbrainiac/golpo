import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/queue_harness.dart';

/// Usage: a screen reader is on and the queue holds three books
Future<void> aScreenReaderIsOnAndTheQueueHoldsThreeBooks(
  WidgetTester tester,
) async {
  ensureScreenReader(tester);
  final books = await queueBooks(tester, ['Emma', 'Persuasion', 'Ulysses']);
  playerScenario.queueIds = [for (final b in books) b.id];
  expect(queuedIds(tester), playerScenario.queueIds);
}
