import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';

import '../support/notifications_off_world.dart';

/// Usage: the {'Notifications are off'} hint is shown with a link to system settings
///
/// The hint is on the Downloads tab, and its link goes to the system settings
/// of the app (a recording opener stands in for the system).
Future<void> theHintIsShownWithALinkToSystemSettings(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(notificationsOffHintKey), findsOneWidget);
  expect(find.text('$param1.'), findsOneWidget);
  expect(settingsOpener!.opened, 0);
  await tester.tap(find.byKey(notificationsOffLinkKey));
  await tester.pump();
  expect(settingsOpener!.opened, 1, reason: 'the link opens the settings');
}
