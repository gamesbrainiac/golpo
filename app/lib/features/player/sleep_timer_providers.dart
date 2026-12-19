import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_providers.dart';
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

/// The one sleep timer of the playback engine. Follows the fade-out and
/// shake-to-extend settings, now and when they change.
final sleepTimerProvider = FutureProvider<SleepTimer>((ref) async {
  final engine = await ref.watch(playbackEngineProvider.future);
  final settings = await ref.watch(playbackSettingsStoreProvider.future);
  final timer = SleepTimer(
    engine: engine,
    clock: ref.watch(playbackClockProvider),
    fadeOut: await settings.sleepFadeOut(),
    shakeToExtend: await settings.shakeToExtend(),
    autoWindow: await settings.sleepAutoWindow(),
    shakes: ref.watch(shakeSourceProvider),
  );
  ref.onDispose(() => unawaited(timer.dispose()));
  ref.listen(playbackSettingsProvider, (_, next) {
    final values = next.value;
    if (values == null) return;
    timer
      ..fadeOut = values.sleepFadeOut
      ..shakeToExtend = values.shakeToExtend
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
