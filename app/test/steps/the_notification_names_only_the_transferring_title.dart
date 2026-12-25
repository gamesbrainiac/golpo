import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the notification names only the transferring title
Future<void> theNotificationNamesOnlyTheTransferringTitle(
  WidgetTester tester,
) async {
  final summary = preparingWorld.notificationSummary!;
  expect(summary.title, 'Transferring Title');
  expect(summary.text, isNot(contains('Prepared Title')));
}
