import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

import 'notification_harness.dart';
import 'player_harness.dart';
import 'player_ui_harness.dart';
import 'shell_harness.dart';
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
Future<void> turnSleepNotificationsOn(WidgetTester tester) =>
    setSleepNotifications(tester, on: true);

/// Sets the "Sleep timer" notification type switch in the settings store.
/// Loads no book: a scenario may still name the one it plays.
Future<void> setSleepNotifications(
  WidgetTester tester, {
  required bool on,
}) async {
  await ensureGolpoApp(tester);
  final store = await appContainer(tester)
      .read(playbackSettingsStoreProvider.future);
  await store.setSleepTimerNotifications(on: on);
}

/// Lets the running timer fire and its expiry pause playback.
Future<void> letTimerFire(WidgetTester tester) async {
  final timer = await appSleepTimer(tester);
  await passSleepTime(tester, timer.remaining + const Duration(seconds: 1));
  expect(timer.state.status, SleepTimerStatus.expired);
  stoppedPosition = appContainer(tester)
      .read(playbackEngineProvider)
      .requireValue
      .state
      .position;
}

/// Where the book stood when the timer last stopped it.
Duration stoppedPosition = Duration.zero;

/// The iOS "paused" notification on screen now, if any (the sleep timer
/// notification id is shared with the Android countdown).
LocalNotification? pausedNotification() => countdownNotification();

/// Brings the iOS notification up the way a user's night does: iOS, the
/// type on, "Dracula" playing with a timer, the app in the background, the
/// timer fires.
Future<void> iosPausedNotificationShown(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.ios;
  playerScenario.title = 'Dracula';
  await setSleepNotifications(tester, on: true);
  await startSleepTimer(tester, 15);
  await sendAppToBackground(tester);
  await letTimerFire(tester);
}

/// The playback engine of the running app.
Future<PlaybackEngine> appEngine(WidgetTester tester) =>
    appContainer(tester).read(playbackEngineProvider.future);

/// Brings the app back to the front the way iOS does for a tap on a
/// notification: inactive, then resumed.
Future<void> bringAppToFront(WidgetTester tester) async {
  tester.binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}
