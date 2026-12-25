import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import '../support/player_ui_harness.dart';
import '../support/queue_harness.dart';

/// Usage: the user chooses {'Add to queue'} on a library row
///
/// Seeds the scenario's book (and one already queued before it), then chooses
/// the entry in the row's actions menu.
Future<void> theUserChoosesOnALibraryRow(
  WidgetTester tester,
  String param1,
) async {
  expect(param1, 'Add to queue');
  await seedQueueBook(playerScenario.title);
  await addToQueueFromRow(tester, playerScenario.title);
  expect(find.byKey(rowAddToQueueKey), findsNothing);
}
