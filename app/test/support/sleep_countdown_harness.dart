import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import 'notification_harness.dart';
import 'player_harness.dart';
import 'player_ui_harness.dart';
import 'sleep_timer_harness.dart';

/// The sleep timer countdown notification on screen now, if any.
LocalNotification? countdownNotification() =>
    testNotifier.active[sleepTimerNotificationId];

/// Lets the app's async work (the notification queue reads the settings and
/// the permission) finish after the fake clock moved.
Future<void> settleCountdown(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// Moves the fake clock by [by] in one jump (the timer's ticks and expiry
/// fire inside it) and lets the app settle.
Future<void> passSleepTime(WidgetTester tester, Duration by) async {
  testPlayer.clock.advance(by);
  await tester.pump();
  await settleCountdown(tester);
}

/// The timer of the scenario, started (15 minutes) if none runs, and moved
/// until [left] remain.
Future<SleepTimer> timerWithLeft(WidgetTester tester, Duration left) async {
  await ensureBookLoaded(tester);
  var timer = await appSleepTimer(tester);
  if (!timer.state.isRunning) timer = await startSleepTimer(tester, 15);
  final more = timer.remaining - left;
  if (more > Duration.zero) await passSleepTime(tester, more);
  return timer;
}

/// Puts the app in the background the way Android does: inactive, hidden,
/// paused.
Future<void> sendAppToBackground(WidgetTester tester) async {
  final binding = tester.binding;
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }
  addTearDown(
    () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
  );
}

/// Taps the button of the countdown notification whose label is [label], as
/// Android delivers one that does not open the app.
Future<void> tapCountdownAction(WidgetTester tester, String label) async {
  final note = countdownNotification();
  expect(note, isNotNull, reason: 'no countdown notification is shown');
  final action = note!.actions.where((a) => a.label == label).single;
  expect(action.opensApp, isFalse, reason: 'handled from the background');
  testNotifier.tap(actionId: action.id, inBackground: true);
  await tester.pump();
  await settleCountdown(tester);
}

/// The engine's status, for "playback continues".
PlaybackStatus enginePlaybackStatus(WidgetTester tester) =>
    appContainer(tester).read(playbackEngineProvider).requireValue.state.status;

/// Turns the "Sleep timer" notification type on in the settings store.
Future<void> turnSleepNotificationsOn(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  final store = await appContainer(tester)
      .read(playbackSettingsStoreProvider.future);
  await store.setSleepTimerNotifications(on: true);
}

/// The playback engine of the running app.
Future<PlaybackEngine> appEngine(WidgetTester tester) =>
    appContainer(tester).read(playbackEngineProvider.future);
