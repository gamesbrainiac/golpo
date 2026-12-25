// The iOS notification after the sleep timer paused playback (PLY-411), with
// the fake notifier and the platform chosen per test. The Android countdown
// is PLY-410's: here it only has to stay as it was.
@Tags(['sleep-timer'])
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/notification_harness.dart';
import '../../support/player_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/sleep_countdown_harness.dart' hide appEngine;
import '../../support/sleep_timer_harness.dart';

Future<void> _ios(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.ios;
  playerScenario.title = 'Dracula';
}

LocalNotification? _shown() => testNotifier.active[sleepTimerNotificationId];

void main() {
  testWidgets(
    'iOS: posted once on the pause, exact words, passive, no prompt',
    (tester) async {
      await _ios(tester);
      await iosPausedNotificationShown(tester);
      final note = _shown()!;
      expect(note.title, 'Sleep timer paused');
      expect(note.body, 'Dracula');
      expect(note.payload, sleepTimerNotificationPayload);
      expect(note.actions, isEmpty);
      expect(note.passive, isTrue);
      expect(note.silent, isTrue);
      expect(testNotifier.shown, hasLength(1));
      // The only prompt is the one the timer start made (asked once).
      expect(testNotifier.requests, lessThanOrEqualTo(1));
    },
  );

  testWidgets('iOS: nothing in the countdown window, only after the pause', (
    tester,
  ) async {
    await _ios(tester);
    await setSleepNotifications(tester, on: true);
    await timerWithLeft(tester, sleepCountdownWindow);
    await sendAppToBackground(tester);
    expect(testNotifier.shown, isEmpty, reason: 'no countdown on iOS');
    await letTimerFire(tester);
    expect(testNotifier.shown, hasLength(1));
  });

  testWidgets('iOS: removed when playback resumes', (tester) async {
    await _ios(tester);
    await iosPausedNotificationShown(tester);
    final engine = appEngine(tester);
    await engine.play();
    await settleCountdown(tester);
    expect(_shown(), isNull);
  });

  testWidgets('iOS: removed when the app is opened', (tester) async {
    await _ios(tester);
    await iosPausedNotificationShown(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await settleCountdown(tester);
    expect(_shown(), isNull);
  });

  testWidgets('iOS: a tap opens the player on that book, paused', (
    tester,
  ) async {
    await _ios(tester);
    await iosPausedNotificationShown(tester);
    final before = appEngine(tester).state.position;

    await bringAppToFront(tester);
    testNotifier.tap(payload: sleepTimerNotificationPayload);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(playerCoverKey), findsOneWidget);
    expect(find.text('Dracula'), findsWidgets);
    final state = appEngine(tester).state;
    expect(state.isPlaying, isFalse);
    expect(state.position, before);
  });

  testWidgets('iOS: a second fire does not duplicate it', (tester) async {
    await _ios(tester);
    await iosPausedNotificationShown(tester);
    final engine = appEngine(tester);
    await engine.play();
    await settleCountdown(tester);
    final timer = await appSleepTimer(tester);
    timer.startPreset(5);
    await letTimerFire(tester);
    expect(testNotifier.active, hasLength(1));
    expect(
      testNotifier.shown.every((n) => n.id == sleepTimerNotificationId),
      isTrue,
    );
  });

  testWidgets('iOS: in the foreground nothing is posted', (tester) async {
    await _ios(tester);
    await setSleepNotifications(tester, on: true);
    await startSleepTimer(tester, 15);
    await bringAppToFront(tester);
    await letTimerFire(tester);
    expect(testNotifier.shown, isEmpty);
  });

  testWidgets('iOS: type off posts nothing and the timer still pauses', (
    tester,
  ) async {
    await _ios(tester);
    await setSleepNotifications(tester, on: false);
    await startSleepTimer(tester, 15);
    await sendAppToBackground(tester);
    await letTimerFire(tester);
    expect(testNotifier.shown, isEmpty);
    expect(enginePlaybackStatus(tester), isNot(PlaybackStatus.playing));
  });

  testWidgets('iOS: permission denied posts nothing and asks at most once', (
    tester,
  ) async {
    await _ios(tester);
    testNotifier
      ..current = NotificationPermissionStatus.denied
      ..answer = NotificationPermissionStatus.denied;
    await setSleepNotifications(tester, on: true);
    await startSleepTimer(tester, 15);
    await sendAppToBackground(tester);
    await letTimerFire(tester);
    final engine = appEngine(tester);
    await engine.play();
    await settleCountdown(tester);
    (await appSleepTimer(tester)).startPreset(5);
    await letTimerFire(tester);
    expect(testNotifier.shown, isEmpty);
    expect(testNotifier.requests, 1, reason: 'asked once, never again');
    expect(enginePlaybackStatus(tester), isNot(PlaybackStatus.playing));
  });

  testWidgets('Android: no paused notification, the countdown ends with it', (
    tester,
  ) async {
    playerScenario.title = 'Dracula';
    await setSleepNotifications(tester, on: true);
    await timerWithLeft(tester, sleepCountdownWindow);
    expect(countdownNotification(), isNotNull);
    await sendAppToBackground(tester);
    await letTimerFire(tester);
    expect(_shown(), isNull);
    expect(
      testNotifier.shown.where((n) => n.title == 'Sleep timer paused'),
      isEmpty,
    );
  });
}
