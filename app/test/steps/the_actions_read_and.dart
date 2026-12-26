import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_text.dart';

import '../support/notification_privacy_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the actions read {'Pause Dracula'}, {'Cancel Dracula'}, {'Play Dracula'} and {'Sign in to continue Dracula'}
///
/// Pause and Cancel are the Downloads tab's own words for the summary's
/// buttons (Kotlin builds the same text: QueueNotificationTest.kt); Play and
/// Sign in are the spoken labels of the posted notifications.
Future<void> theActionsReadAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
  String param4,
) async {
  final w = privacyWorld;
  expect(DownloadsText.label(w.summary.actionLabel, w.summary.title), param1);
  expect(DownloadsText.label(DownloadsText.cancel, w.summary.title), param2);
  expect(w.action('Play').spokenLabel, param3);
  expect(w.action('Sign in').spokenLabel, param4);
  releaseScreenReader();
}
