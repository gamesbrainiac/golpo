import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/notification_tap_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the media notification or lock-screen card is shown
///
/// A book is loaded and playing (that is what shows the notification) while
/// the app is on the Library with the full-screen player closed. The host has
/// no media session; the platform's click on the notification is the
/// `notificationClicks` stream of the harness.
Future<void> theMediaNotificationOrLockscreenCardIsShown(
  WidgetTester tester,
) async {
  await ensureAppWithNotificationTaps(tester);
  await ensureBookLoaded(tester);
  expect(find.byKey(miniPlayerOpenKey), findsOneWidget);
  expect(find.byKey(playerCoverKey), findsNothing);
}
