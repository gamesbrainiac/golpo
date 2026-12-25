import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/queue_sheet.dart';

import '../support/player_ui_harness.dart';
import '../support/queue_harness.dart';

/// Usage: the user opens the item actions
///
/// Opens the queue from the player and the actions of the middle book.
Future<void> theUserOpensTheItemActions(WidgetTester tester) async {
  await openQueueSheet(tester);
  await tester.tap(find.byKey(queueRowActionsKey(playerScenario.queueIds[1])));
  await tester.pumpAndSettle();
}
