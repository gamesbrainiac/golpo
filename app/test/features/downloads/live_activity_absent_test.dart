// Task 3.7 of add-open-distribution (spec open-distribution-ios, "Live
// Activity extension may be removed"): a sideloading tool removed the Live
// Activity extension, so the Runner answers `unsupported`. The app shows
// progress in the app only, asks the platform nothing more, shows no error,
// offers no switch for a surface that is not there, and the "finished" and
// "needs attention" notifications are untouched.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/download_notification_harness.dart';
import '../../support/downloads_harness.dart';
import '../../support/live_activity_harness.dart';
import '../../support/notification_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the bridge without the extension', () {
    late LiveActivityWorld w;
    late FakeLiveActivityPlatform p;
    var unsupportedTold = 0;

    setUp(() {
      unsupportedTold = 0;
      w = LiveActivityWorld(onUnsupported: () => unsupportedTold++);
      p = w.platform..available = LiveActivityAvailability.unsupported;
    });

    test('is asked once, starts nothing, tells the app once', () async {
      final item = w.s.item('Dracula', totalMb: 500, percent: 10);
      await w.setQueue([item]);
      await w.setQueue([w.s.moved(item, 100000000)]);
      await w.bridge.foregrounded();
      w.bridge.backgrounded();
      await w.bridge.foregrounded();
      w.bridge.recheck();
      await w.setQueue([w.s.moved(item, 200000000)]);
      expect(p.count('availability'), 1, reason: 'no repeated attempts');
      expect(p.count('start'), 0);
      expect(p.count('update'), 0);
      expect(unsupportedTold, 1);
    });

    test('a download that ends sends nothing to the platform', () async {
      final item = w.s.item('Dracula', totalMb: 500, percent: 10);
      await w.setQueue([item]);
      p.calls.clear();
      await w.setQueue([
        w.s.item('Dracula', state: DownloadEntryState.finished),
      ]);
      await w.setQueue(const []);
      expect(p.calls, isEmpty);
    });

    test('the probe at launch asks once and nothing else', () async {
      w.start();
      await w.bridge.probe();
      await w.bridge.probe();
      expect(p.calls, ['availability']);
      expect(unsupportedTold, 1);
    });

    test('the system setting off is not the same: it is asked again', () async {
      p.available = LiveActivityAvailability.disabled;
      final item = w.s.item('Dracula');
      await w.setQueue([item]);
      await w.bridge.foregrounded();
      expect(p.count('availability'), 2);
      expect(unsupportedTold, 0);
    });

    test('a channel that fails is the same state, with no error out', () async {
      p.failWith = PlatformException(code: 'x');
      await w.setQueue([w.s.item('Dracula')]);
      // The fake throws on every call; the bridge only logs it.
      expect(p.count('start'), 0);
    });
  });

  group('over the real channel', () {
    const channel = MethodChannel(liveActivityChannelName);
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'no handler at all (no Runner): unsupported, nothing thrown',
      () async {
        final platform = ChannelLiveActivityPlatform();
        expect(
          await platform.availability(),
          LiveActivityAvailability.unsupported,
        );
        expect(await platform.start(_state), isFalse);
        expect(await platform.update(_state), LiveActivityUpdate.updated);
        await platform.end();
      },
    );

    test('a question that fails once is "not now", never final', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => throw PlatformException(code: 'x'),
          );
      expect(
        await ChannelLiveActivityPlatform().availability(),
        LiveActivityAvailability.disabled,
      );
    });

    test('the Runner says "unsupported" (extension removed)', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return call.method == 'availability' ? 'unsupported' : false;
          });
      expect(
        await ChannelLiveActivityPlatform().availability(),
        LiveActivityAvailability.unsupported,
      );
    });
  });

  group('in the app', () {
    testWidgets('no switch for a surface outside the app; finished and '
        'needs-attention still post', (tester) async {
      final platform = FakeLiveActivityPlatform()
        ..available = LiveActivityAvailability.unsupported;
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
      final container = appContainer(tester);
      final sub = container.listen(liveActivityProvider, (_, _) {});
      addTearDown(sub.close);
      await tester.pumpAndSettle();
      expect(container.read(liveActivityUnsupportedProvider), isTrue);
      expect(platform.calls, ['availability']);

      await openNotificationSettings(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(downloadProgressNotificationsSwitchKey), findsNothing);
      await showNotificationSwitch(
        tester,
        downloadFinishedNotificationsSwitchKey,
      );
      expect(
        find.byKey(downloadAttentionNotificationsSwitchKey),
        findsOneWidget,
      );

      final notifier = await appDownloadNotifier(tester);
      Future<bool> post(DownloadNotificationType type) =>
          notifier.post(type, id: type.index, title: 'Dracula', body: '');
      expect(await post(DownloadNotificationType.finished), isTrue);
      expect(await post(DownloadNotificationType.attention), isTrue);
    });
  });
}

const _state = LiveActivityState(
  title: 'Dracula',
  phase: LiveActivityPhase.downloading,
  bytesDone: 5,
  totalBytes: 10,
);
