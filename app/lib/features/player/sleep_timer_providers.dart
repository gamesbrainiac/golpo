import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/notifications/flutter_local_notifier.dart';
import 'package:golpo_core/golpo_core.dart';

// The sleep timer's wiring (add-playback task 4.7).
//
// One [SleepTimer] per engine, created next to it, so it keeps counting with
// no UI: the engine, the audio_service handler and this timer live in the
// same isolate (the provider scope), and `mediaSessionProvider` hands the
// timer to the handler. The timer is never restored after the process died.

class _NoShakes implements ShakeSource {
  const _NoShakes();

  @override
  Stream<void> get shakes => const Stream<void>.empty();
}

/// Where shakes come from. The default delivers nothing: the app has no
/// accelerometer adapter yet (owner decision: platform channel or a sensors
/// package). Tests override it with a `ManualShakeSource`.
final shakeSourceProvider = Provider<ShakeSource>((ref) => const _NoShakes());

/// Whether the app can detect a shake. False: the app has no sensor (owner
/// decision of 2026-12-22: tap only for now), so "Shake to extend" is hidden,
/// the stored preference is left as it is and counts as off. Turn it on only
/// together with a real [shakeSourceProvider].
final shakeAvailableProvider = Provider<bool>((ref) => false);

/// The platform's local notifications. Tests must override it with a
/// `FakeLocalNotifier` (the test harnesses do); the real one only talks to
/// the plugin on Android and iOS and never prompts by itself.
final localNotifierProvider = Provider<LocalNotifier>(
  (ref) => FlutterLocalNotifier(),
);

/// The sleep timer's notification type: its switch, channel and permission
/// rules over the notifier and the settings store.
final sleepTimerNotificationsProvider = FutureProvider<SleepTimerNotifications>(
  (ref) async => SleepTimerNotifications(
    notifier: ref.watch(localNotifierProvider),
    settings: await ref.watch(playbackSettingsStoreProvider.future),
  ),
);

// The screen counts as on while the app shows (resumed or inactive, or no
// state reported yet). With the app in the background the screen may still be
// on, but nothing reports it, so the countdown then keeps its slower pace.
bool _appIsForeground() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;
}

/// The one sleep timer of the playback engine. Follows the fade-out and
/// shake-to-extend settings, now and when they change.
final sleepTimerProvider = FutureProvider<SleepTimer>((ref) async {
  final engine = await ref.watch(playbackEngineProvider.future);
  final settings = await ref.watch(playbackSettingsStoreProvider.future);
  final shakeAvailable = ref.watch(shakeAvailableProvider);
  final notifications = await ref.watch(sleepTimerNotificationsProvider.future);
  final session = ref.watch(remotePlaybackSessionProvider);
  final timer = SleepTimer(
    engine: engine,
    clock: ref.watch(playbackClockProvider),
    fadeOut: await settings.sleepFadeOut(),
    shakeToExtend: shakeAvailable && await settings.shakeToExtend(),
    autoWindow: await settings.sleepAutoWindow(),
    shakes: ref.watch(shakeSourceProvider),
    playedSpeed: session == null
        ? null
        : (chosen) => session.state.shownSpeed(chosen),
  );
  ref.onDispose(() => unawaited(timer.dispose()));
  // Android: the countdown notification in the last 5 minutes, with "Add 10
  // min" and "Turn off" handled here (the isolate of the timer and the audio
  // handler), whether or not any screen exists.
  final onIos = ref.watch(outputPlatformProvider) == OutputPlatform.ios;
  if (!kIsWeb && !onIos && defaultTargetPlatform == TargetPlatform.android) {
    final countdown = SleepTimerCountdown(
      timer: timer,
      engine: engine,
      notifications: notifications,
      actions: ref.watch(localNotifierProvider).taps,
      screenOn: _appIsForeground,
    );
    ref.onDispose(() => unawaited(countdown.dispose()));
  }
  // iOS: one notification after the timer paused playback (task 4.11), shown
  // only while the app is in the background and removed when it is opened.
  if (!kIsWeb && onIos) {
    final paused = SleepTimerPausedNotice(
      timer: timer,
      engine: engine,
      notifications: notifications,
      inForeground: () =>
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    final lifecycle = AppLifecycleListener(onResume: paused.appOpened);
    ref.onDispose(() {
      lifecycle.dispose();
      unawaited(paused.dispose());
    });
  }
  // The first timer start asks for the notification permission, once (never
  // at launch; the rules are in SleepTimerNotifications).
  var wasRunning = timer.state.status == SleepTimerStatus.running;
  final starts = timer.states.listen((state) {
    final running = state.status == SleepTimerStatus.running;
    if (running && !wasRunning) unawaited(notifications.onTimerStarted());
    wasRunning = running;
  });
  ref.onDispose(() => unawaited(starts.cancel()));
  ref.listen(playbackSettingsProvider, (_, next) {
    final values = next.value;
    if (values == null) return;
    timer
      ..fadeOut = values.sleepFadeOut
      ..shakeToExtend = shakeAvailable && values.shakeToExtend
      ..autoWindow = values.sleepAutoWindow;
  });
  return timer;
});

/// The timer's state for the UI: idle until the timer exists, then every
/// change (once a second while it counts).
final sleepTimerStateProvider = StreamProvider<SleepTimerState>((ref) async* {
  final timer = await ref.watch(sleepTimerProvider.future);
  yield timer.state;
  yield* timer.states;
});
