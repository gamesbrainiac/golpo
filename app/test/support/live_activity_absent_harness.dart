// The app as a sideloading tool leaves it when it removed the Live Activity
// extension (open-distribution-ios, "Live Activity extension may be removed"
// and "Entitlements that sideloading cannot grant degrade gracefully"): the
// real app over a platform that answers `unsupported`, and the scripted
// download queue of the downloads scenarios.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo_core/golpo_core.dart';

import 'download_notification_harness.dart';
import 'downloads_harness.dart';
import 'live_activity_harness.dart';
import 'player_ui_harness.dart';
import 'shell_harness.dart';

FakeLiveActivityPlatform? _platform;

/// The fake platform of the running scenario (its calls are what the app asked).
FakeLiveActivityPlatform get absentExtensionPlatform =>
    _platform ??
    (throw StateError('the app was not run without the extension'));

/// Pumps the real app whose Live Activity part is absent, with the downloads
/// queue of [downloadsScenario], and lets the app ask the platform once.
Future<void> pumpAppWithoutTheExtension(WidgetTester tester) async {
  final platform = _platform = FakeLiveActivityPlatform()
    ..available = LiveActivityAvailability.unsupported;
  addTearDown(() => _platform = null);
  await pumpGolpoApp(
    tester,
    overrides: [
      liveActivityEnabledProvider.overrideWithValue(true),
      liveActivityPlatformProvider.overrideWithValue(platform),
      liveActivityQueueProvider.overrideWith(
        (ref) async => downloadsScenario.controller,
      ),
    ],
  );
  final sub = appContainer(tester).listen(liveActivityProvider, (_, _) {});
  addTearDown(sub.close);
  await tester.pumpAndSettle();
}

/// Starts a download in the scripted queue, moves it, and finishes it, then
/// posts the finished notification the way the app does.
Future<void> runADownloadToTheEnd(WidgetTester tester) async {
  final s = downloadsScenario;
  final item = s.item('Beacon Second Reader', totalMb: 50, percent: 10);
  s.controller.set([item]);
  await tester.pump();
  s.controller.set([s.moved(item, 25000000)]);
  await tester.pump();
  s.controller.set([
    s.item('Beacon Second Reader', state: DownloadEntryState.finished),
  ]);
  await tester.pump();
  final notifier = await appDownloadNotifier(tester);
  expect(
    await notifier.post(
      DownloadNotificationType.finished,
      id: 1,
      title: 'Beacon Second Reader',
      body: '',
    ),
    isTrue,
  );
}
