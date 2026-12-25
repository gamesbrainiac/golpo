import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the user taps {'Play'} on a finished notification
///
/// The book "Dracula" finished in the background earlier, if the scenario
/// did not finish one already.
Future<void> theUserTapsOnAFinishedNotification(
  WidgetTester tester,
  String param1,
) async {
  if (shownFinishedNotification == null) {
    await finishBooksInBackground(tester, ['Dracula']);
  }
  await tapOutcomeAction(tester, param1);
}
