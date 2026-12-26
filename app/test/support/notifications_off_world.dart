// Shared by the steps of the "Notifications are off" hint scenarios (screen and
// settings link): the app runs with the system refusing notifications, the
// hint is read on the real Downloads tab and its link goes to a recording
// opener instead of the system settings.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/notifications_off_hint.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/system_settings/system_settings_opener.dart';
import 'package:golpo_core/acquisition/testing.dart';

import 'download_notification_harness.dart';
import 'import_harness.dart' show appContainer;
import 'shell_harness.dart';

/// Opens the system settings of the app: here it only counts.
final class RecordingSettingsOpener implements SystemSettingsOpener {
  int opened = 0;

  @override
  Future<bool> openAppSettings() async {
    opened++;
    return true;
  }
}

/// The opener the running scenario's app was given.
RecordingSettingsOpener? settingsOpener;

/// The manager's side of the scenario's download (null before one ran).
FakeDownloadSink? startedDownload;

/// Pumps the app once with the recording opener (the permission was set by
/// the scenario before; the platform reads it).
Future<void> pumpAppWithRecordingOpener(WidgetTester tester) async {
  if (golpoAppPumped) return;
  final opener = RecordingSettingsOpener();
  settingsOpener = opener;
  addTearDown(() {
    settingsOpener = null;
    startedDownload = null;
  });
  await pumpGolpoApp(
    tester,
    overrides: [systemSettingsOpenerProvider.overrideWithValue(opener)],
  );
}

/// A download starts through the app's sink, the way a tap on Download does.
Future<void> startDownloadWithRefusedNotifications(WidgetTester tester) async {
  await pumpAppWithRecordingOpener(tester);
  final sink = await startDownload(tester);
  startedDownload = (sink as NotifyingEnqueueSink).inner as FakeDownloadSink;
}

/// Opens the Downloads tab with a tap on the bottom bar. The refusal is an
/// earlier answer of the user, so the app has asked once (the hint shows only
/// for a permission that was asked and refused).
Future<void> openDownloadsTabByTap(WidgetTester tester) async {
  await pumpAppWithRecordingOpener(tester);
  final store = await appContainer(tester)
      .read(playbackSettingsStoreProvider.future);
  await store.setNotificationPermissionAsked();
  await tester.tap(navDestination('Downloads'));
  await tester.pumpAndSettle();
}
