import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: it shows {'Dracula'}, {'42%'}, {'210 MB of 500 MB'}, {'12 min left'} and {'2 queued'}
///
/// The title, and each part on the line under it, of the summary sent to
/// the native notification (which shows them as sent, titles and counts
/// only: QueueNotificationTest).
Future<void> itShowsAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
  String param5,
) async {
  final shown = progressNotificationWorld.platform.shown;
  expect(shown.title, param1);
  expect(shown.text.split(' · '), [param2, param3, param4, param5]);
  expect(shown.actionLabel, 'Pause');
}
