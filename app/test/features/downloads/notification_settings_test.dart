// The download notification types (task 3.26 of add-search-and-downloads;
// spec downloads, "Download notification settings"): three switches on by
// default, three Android channels, the permission asked at the first
// download and never at launch, and the "Notifications are off" hints.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/download_notification_harness.dart';
import '../../support/notification_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';

void main() {
  group('the switches in Settings', () {
    testWidgets(
      'three switches, each on by default, 44 pt, spoken with state',
      (tester) async {
        await openNotificationSettings(tester);
        for (final (key, title, _) in downloadSwitches) {
          await showNotificationSwitch(tester, key);
          expect(
            spokenText(nodeOf(tester, key)),
            '$title notifications, on',
            reason: title,
          );
          expect(
            tester.getSize(find.byKey(key)).height,
            greaterThanOrEqualTo(44),
            reason: title,
          );
        }
      },
    );

    testWidgets('turning one off is saved, kept across a restart, and leaves '
        'the others on', (tester) async {
      await showNotificationSwitch(
        tester,
        downloadProgressNotificationsSwitchKey,
      );
      await tester.tap(find.byKey(downloadProgressNotificationsSwitchKey));
      await tester.pumpAndSettle();
      final stored = await appDownloadSwitches(tester);
      expect(await stored.isOn(DownloadNotificationType.progress), isFalse);
      expect(await stored.isOn(DownloadNotificationType.finished), isTrue);
      expect(await stored.isOn(DownloadNotificationType.attention), isTrue);

      await restartGolpoApp(tester);
      await showNotificationSwitch(
        tester,
        downloadProgressNotificationsSwitchKey,
      );
      expect(
        notificationSwitchIsOn(tester, downloadProgressNotificationsSwitchKey),
        isFalse,
      );
      expect(
        notificationSwitchIsOn(tester, downloadFinishedNotificationsSwitchKey),
        isTrue,
      );
      expect(
        notificationSwitchIsOn(tester, sleepTimerNotificationsSwitchKey),
        isTrue,
        reason: 'the sleep timer switch is its own',
      );

      await tester.tap(find.byKey(downloadProgressNotificationsSwitchKey));
      await tester.pumpAndSettle();
      expect(
        await (await appDownloadSwitches(tester))
            .isOn(DownloadNotificationType.progress),
        isTrue,
      );
    });
  });

  group('channels', () {
    testWidgets('the first download creates one channel per type, progress '
        'low, and no channel exists before', (tester) async {
      await ensureGolpoApp(tester);
      expect(testNotifier.channels, isEmpty, reason: 'nothing at launch');
      await startDownload(tester);
      final byName = {for (final c in testNotifier.channels) c.name: c};
      expect(byName.keys, {
        'Download progress',
        'Download finished',
        'Needs attention',
      });
      expect(
        byName['Download progress']!.importance,
        LocalNotificationImportance.low,
      );
      expect(
        byName['Download finished']!.importance,
        LocalNotificationImportance.normal,
      );
      expect(
        byName['Needs attention']!.importance,
        LocalNotificationImportance.normal,
      );
      expect({for (final c in testNotifier.channels) c.id}, hasLength(3));
    });

    testWidgets('each type posts only to its own channel', (tester) async {
      final notifier = await appDownloadNotifier(tester);
      for (final type in DownloadNotificationType.values) {
        expect(
          await notifier.post(type, id: type.index, title: 'Dracula', body: ''),
          isTrue,
        );
      }
      expect(
        {for (final n in testNotifier.shown) n.channel.id},
        {
          downloadProgressChannel.id,
          downloadFinishedChannel.id,
          downloadAttentionChannel.id,
        },
      );
      expect(
        testNotifier.shown
            .firstWhere((n) => n.id == DownloadNotificationType.progress.index)
            .channel,
        downloadChannelOf(DownloadNotificationType.progress),
      );
      expect(
        testNotifier.shown
            .firstWhere((n) => n.id == DownloadNotificationType.finished.index)
            .channel,
        downloadChannelOf(DownloadNotificationType.finished),
      );
    });
  });

  group('the switches decide what posts', () {
    testWidgets('progress off posts no progress notification, finished and '
        'attention still follow their own switches', (tester) async {
      final notifier = await appDownloadNotifier(tester);
      final switches = await appDownloadSwitches(tester);
      await switches.setOn(DownloadNotificationType.progress, on: false);

      Future<bool> post(DownloadNotificationType type) =>
          notifier.post(type, id: type.index, title: 'Dracula', body: '');
      expect(await post(DownloadNotificationType.progress), isFalse);
      expect(await post(DownloadNotificationType.finished), isTrue);
      expect(await post(DownloadNotificationType.attention), isTrue);

      await switches.setOn(DownloadNotificationType.finished, on: false);
      expect(await post(DownloadNotificationType.finished), isFalse);
      expect(await post(DownloadNotificationType.attention), isTrue);
      expect(testNotifier.shown.map((n) => n.channel.id), [
        downloadFinishedChannel.id,
        downloadAttentionChannel.id,
        downloadAttentionChannel.id,
      ]);
    });

    testWidgets('a refused permission posts nothing and never throws', (
      tester,
    ) async {
      testNotifier.current = NotificationPermissionStatus.denied;
      final notifier = await appDownloadNotifier(tester);
      expect(
        await notifier.post(
          DownloadNotificationType.finished,
          id: 1,
          title: 'Dracula',
          body: '',
        ),
        isFalse,
      );
      expect(testNotifier.shown, isEmpty);
    });
  });

  group('the permission', () {
    testWidgets('is asked at the first download, once, never at launch', (
      tester,
    ) async {
      testNotifier
        ..current = NotificationPermissionStatus.denied
        ..answer = NotificationPermissionStatus.granted;
      await ensureGolpoApp(tester);
      expect(testNotifier.requests, 0, reason: 'no prompt at launch');
      await startDownload(tester);
      expect(testNotifier.requests, 1);
      await startDownload(tester);
      expect(testNotifier.requests, 1, reason: 'asked once');
    });

    testWidgets('a text download does not ask: text posts no notification', (
      tester,
    ) async {
      testNotifier.current = NotificationPermissionStatus.denied;
      await startDownload(tester, kind: DownloadKind.text);
      expect(testNotifier.requests, 0);
      expect(testNotifier.channels, isEmpty);
    });

    testWidgets('is not asked when every type is off', (tester) async {
      testNotifier.current = NotificationPermissionStatus.denied;
      final switches = await appDownloadSwitches(tester);
      for (final type in DownloadNotificationType.values) {
        await switches.setOn(type, on: false);
      }
      await startDownload(tester);
      expect(testNotifier.requests, 0);
    });

    testWidgets('is not asked again after the sleep timer asked', (
      tester,
    ) async {
      testNotifier.current = NotificationPermissionStatus.denied;
      await ensureGolpoApp(tester);
      final store = await appContainer(tester)
          .read(playbackSettingsStoreProvider.future);
      await store.setNotificationPermissionAsked();
      await startDownload(tester);
      expect(testNotifier.requests, 0, reason: 'one platform permission');
    });

    testWidgets('a refusal shows the hints in Settings and on the Downloads '
        'tab, and downloads still start', (tester) async {
      testNotifier
        ..current = NotificationPermissionStatus.denied
        ..answer = NotificationPermissionStatus.denied;
      final sink = await startDownload(tester);
      expect(testNotifier.requests, 1);
      expect(
        ((sink as NotifyingEnqueueSink).inner as FakeDownloadSink).requests,
        hasLength(1),
        reason: 'the download went on to the manager',
      );

      await tester.tap(navDestination('Downloads'));
      await tester.pumpAndSettle();
      expect(find.byKey(notificationsOffHintKey), findsOneWidget);

      await openNotificationSettings(tester);
      expect(find.byKey(notificationsBlockedHintKey), findsOneWidget);
      // A text hint only: no button opens the system settings from Settings.
      expect(find.byKey(notificationsOffLinkKey), findsNothing);
    });
  });
}
