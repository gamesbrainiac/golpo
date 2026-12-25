import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: a book finishes while the app is in the background
Future<void> aBookFinishesWhileTheAppIsInTheBackground(
  WidgetTester tester,
) async {
  await finishBooksInBackground(tester, ['Dracula']);
}
