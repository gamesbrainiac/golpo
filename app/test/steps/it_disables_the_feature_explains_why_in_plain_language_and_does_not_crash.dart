import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/features/settings/notifications_text.dart';

import '../support/download_notification_harness.dart';
import '../support/live_activity_absent_harness.dart';

/// Usage: it disables the feature, explains why in plain language and does not crash
///
/// The lock screen progress is not offered (no switch), a line in its place
/// says in plain words that it is not available in this install, the
/// notifications that remain are still there, and nothing was thrown.
Future<void> itDisablesTheFeatureExplainsWhyInPlainLanguageAndDoesNotCrash(
  WidgetTester tester,
) async {
  await showNotificationSwitch(tester, downloadFinishedNotificationsSwitchKey);
  expect(find.byKey(downloadProgressNotificationsSwitchKey), findsNothing);
  expect(find.byKey(downloadProgressAbsentKey), findsOneWidget);
  expect(find.text(downloadProgressAbsentLine), findsOneWidget);
  expect(
    downloadProgressAbsentLine,
    isNot(matches(RegExp('entitlement|extension|Live Activity|error|failed'))),
    reason: 'plain words, no jargon',
  );
  expect(find.byKey(downloadAttentionNotificationsSwitchKey), findsOneWidget);
  expect(absentExtensionPlatform.calls, ['availability']);
  expect(tester.takeException(), isNull);
}
