import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the notification counts nothing for the preparing title
Future<void> theNotificationCountsNothingForThePreparingTitle(
  WidgetTester tester,
) async {
  final summary = preparingWorld.notificationSummary!;
  // One title transfers, none is queued behind it: the preparing one is not
  // a queued download.
  expect(summary.queued, 0);
  expect(summary.text, isNot(contains('queued')));
}
