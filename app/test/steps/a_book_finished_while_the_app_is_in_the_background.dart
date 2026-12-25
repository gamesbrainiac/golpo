import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: a book finished while the app is in the background
///
/// The library book "Dracula" finishes downloading in the background: the
/// app's watcher posts its finished notification.
Future<void> aBookFinishedWhileTheAppIsInTheBackground(
  WidgetTester tester,
) async {
  await finishBooksInBackground(tester, ['Dracula']);
}
