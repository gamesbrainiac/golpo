import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: {5} titles finish within a few minutes
///
/// One a minute, in the background.
Future<void> titlesFinishWithinAFewMinutes(
  WidgetTester tester,
  num param1,
) async {
  await finishBooksInBackground(tester, [
    for (var i = 1; i <= param1; i++) 'Title $i',
  ], gap: const Duration(minutes: 1));
}
