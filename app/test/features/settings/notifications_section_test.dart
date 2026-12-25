@Tags(['sleep-timer'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/features/settings/notifications_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/device_fixtures.dart';
import '../../support/notification_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';

PlaybackSettingsStore _store(WidgetTester tester) =>
    appContainer(tester).read(playbackSettingsStoreProvider).requireValue;

void main() {
  testWidgets('the switch is on by default and reads its state', (
    tester,
  ) async {
    await openNotificationSettings(tester);
    expect(
      spokenText(nodeOf(tester, sleepTimerNotificationsSwitchKey)),
      'Sleep timer notifications, on',
    );
    expect(find.byKey(notificationsBlockedHintKey), findsNothing);
    expect(
      tester.getSize(find.byKey(sleepTimerNotificationsSwitchKey)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('turning it off is saved and kept across a restart', (
    tester,
  ) async {
    await openNotificationSettings(tester);
    await tester.tap(find.byKey(sleepTimerNotificationsSwitchKey));
    await tester.pumpAndSettle();
    expect(await _store(tester).sleepTimerNotifications(), isFalse);
    await restartGolpoApp(tester);
    await openNotificationSettings(tester);
    expect(
      spokenText(nodeOf(tester, sleepTimerNotificationsSwitchKey)),
      'Sleep timer notifications, off',
    );
  });

  testWidgets('a refused permission shows the system settings hint', (
    tester,
  ) async {
    testNotifier.current = NotificationPermissionStatus.denied;
    await ensureGolpoApp(tester);
    await _store(tester).setNotificationPermissionAsked();
    await openNotificationSettings(tester);
    expect(find.byKey(notificationsBlockedHintKey), findsOneWidget);
    expect(find.text(notificationsBlockedHint), findsOneWidget);
  });

  testWidgets('a permission never asked shows no hint', (tester) async {
    testNotifier.current = NotificationPermissionStatus.denied;
    await openNotificationSettings(tester);
    expect(find.byKey(notificationsBlockedHintKey), findsNothing);
  });

  testWidgets(
    'a refused permission is also the switch hint for a screen reader',
    (tester) async {
      ensureScreenReader(tester);
      testNotifier.current = NotificationPermissionStatus.denied;
      await ensureGolpoApp(tester);
      await _store(tester).setNotificationPermissionAsked();
      await openNotificationSettings(tester);
      final node = nodeOf(tester, sleepTimerNotificationsSwitchKey);
      expect(node.getSemanticsData().hint, notificationsBlockedHint);
      expect(spokenText(node), 'Sleep timer notifications, on');
      releaseScreenReader();
    },
  );

  testWidgets(
    'the switch reads its state and is 48 points tall at 200 percent text',
    (tester) async {
      useDevice(tester, phone, textScale: 2);
      ensureScreenReader(tester);
      await openNotificationSettings(tester);
      final node = nodeOf(tester, sleepTimerNotificationsSwitchKey);
      expect(spokenText(node), 'Sleep timer notifications, on');
      expect(node.rect.size.height, greaterThanOrEqualTo(48));
      expect(node.rect.size.width, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
      releaseScreenReader();
    },
  );
}
