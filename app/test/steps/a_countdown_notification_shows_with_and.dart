import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: a countdown notification shows {'5 minutes left'} with {'Add 10 min'} and {'Turn off'}
Future<void> aCountdownNotificationShowsWithAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final note = countdownNotification();
  expect(note, isNotNull, reason: 'no countdown notification is shown');
  expect(note!.body, param1);
  expect([for (final a in note.actions) a.label], [param2, param3]);
}
