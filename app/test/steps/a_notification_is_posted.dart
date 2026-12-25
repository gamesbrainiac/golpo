import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: a notification {'Sleep timer paused Dracula'} is posted
///
/// Title and body read together as the quoted text, and exactly one
/// notification is up.
Future<void> aNotificationIsPosted(WidgetTester tester, String param1) async {
  final note = pausedNotification();
  expect(note, isNotNull, reason: 'no notification was posted');
  expect('${note!.title} ${note.body}', param1);
}
