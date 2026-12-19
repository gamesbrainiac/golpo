import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

// The playback settings screen's state (add-playback task 3.10).
//
// Every change goes to the live engine when it exists (its setters keep the
// value, save it and apply it at once; the engine's settingsChanges refreshes
// the media session and the player buttons) and to the settings store
// otherwise (the engine reads the store at its first load, so nothing is
// lost and the screen never creates the engine). Mixing goes through the
// audio session controller when it is running, for the same reason.

/// The values the playback settings screen shows.
final class PlaybackSettingsValues {
  /// Creates the values.
  const PlaybackSettingsValues({
    required this.skipBack,
    required this.skipForward,
    required this.smartRewind,
    required this.autoPlayNext,
    required this.bookmarkOnPlay,
    required this.bookmarkOnSkip,
    required this.mixWithOthers,
    required this.volumeBoost,
    required this.sleepFadeOut,
    required this.shakeToExtend,
    this.sleepAutoWindow = const SleepTimerWindow(),
  });

  /// The skip back interval.
  final Duration skipBack;

  /// The skip forward interval.
  final Duration skipForward;

  /// The smart rewind policy (switch and step table).
  final SmartRewindPolicy smartRewind;

  /// Whether the next book starts when one ends.
  final bool autoPlayNext;

  /// Whether starting playback adds an automatic bookmark.
  final bool bookmarkOnPlay;

  /// Whether a long skip or seek adds an automatic bookmark.
  final bool bookmarkOnSkip;

  /// Whether other apps' audio keeps playing.
  final bool mixWithOthers;

  /// Whether volume boost is on (Android only).
  final bool volumeBoost;

  /// Whether the sleep timer fades the volume before it pauses.
  final bool sleepFadeOut;

  /// Whether a shake extends the sleep timer or resumes after it fired.
  final bool shakeToExtend;

  /// The sleep timer's auto-activate window.
  final SleepTimerWindow sleepAutoWindow;

  /// A copy with the given values replaced.
  PlaybackSettingsValues copyWith({
    Duration? skipBack,
    Duration? skipForward,
    SmartRewindPolicy? smartRewind,
    bool? autoPlayNext,
    bool? bookmarkOnPlay,
    bool? bookmarkOnSkip,
    bool? mixWithOthers,
    bool? volumeBoost,
    bool? sleepFadeOut,
    bool? shakeToExtend,
    SleepTimerWindow? sleepAutoWindow,
  }) => PlaybackSettingsValues(
    skipBack: skipBack ?? this.skipBack,
    skipForward: skipForward ?? this.skipForward,
    smartRewind: smartRewind ?? this.smartRewind,
    autoPlayNext: autoPlayNext ?? this.autoPlayNext,
    bookmarkOnPlay: bookmarkOnPlay ?? this.bookmarkOnPlay,
    bookmarkOnSkip: bookmarkOnSkip ?? this.bookmarkOnSkip,
    mixWithOthers: mixWithOthers ?? this.mixWithOthers,
    volumeBoost: volumeBoost ?? this.volumeBoost,
    sleepFadeOut: sleepFadeOut ?? this.sleepFadeOut,
    shakeToExtend: shakeToExtend ?? this.shakeToExtend,
    sleepAutoWindow: sleepAutoWindow ?? this.sleepAutoWindow,
  );
}

/// The playback settings, read from the store and changed by the screen.
final playbackSettingsProvider =
    AsyncNotifierProvider<PlaybackSettingsController, PlaybackSettingsValues>(
      PlaybackSettingsController.new,
    );

/// Reads and changes the playback settings.
class PlaybackSettingsController extends AsyncNotifier<PlaybackSettingsValues> {
  @override
  Future<PlaybackSettingsValues> build() async {
    final store = await ref.watch(playbackSettingsStoreProvider.future);
    return PlaybackSettingsValues(
      skipBack: await store.skipBack(),
      skipForward: await store.skipForward(),
      smartRewind: await store.smartRewind(),
      autoPlayNext: await store.autoPlayNext(),
      bookmarkOnPlay: await store.autoBookmarkOnPlay(),
      bookmarkOnSkip: await store.autoBookmarkOnSkip(),
      mixWithOthers: await store.mixWithOthers(),
      volumeBoost: await store.volumeBoost(),
      sleepFadeOut: await store.sleepFadeOut(),
      shakeToExtend: await store.shakeToExtend(),
      sleepAutoWindow: await store.sleepAutoWindow(),
    );
  }

  /// The live engine, or null when none was created yet.
  Future<PlaybackEngine?> _engine() async =>
      ref.read(playbackEngineProvider.exists)
      ? await ref.read(playbackEngineProvider.future)
      : null;

  void _show(PlaybackSettingsValues Function(PlaybackSettingsValues) change) {
    final current = state.value;
    if (current != null) state = AsyncData(change(current));
  }

  /// Sets the skip back interval (one of [allowedSkipSeconds]).
  Future<void> setSkipBack(Duration interval) async {
    checkSkipInterval(interval);
    _show((v) => v.copyWith(skipBack: interval));
    final engine = await _engine();
    if (engine != null) return engine.setSkipBackInterval(interval);
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setSkipBack(interval);
  }

  /// Sets the skip forward interval (one of [allowedSkipSeconds]).
  Future<void> setSkipForward(Duration interval) async {
    checkSkipInterval(interval);
    _show((v) => v.copyWith(skipForward: interval));
    final engine = await _engine();
    if (engine != null) return engine.setSkipForwardInterval(interval);
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setSkipForward(interval);
  }

  /// Turns smart rewind on or off; the step table is kept.
  Future<void> setSmartRewind({required bool on}) async {
    final current = state.value;
    if (current == null) return;
    final policy = current.smartRewind.withEnabled(on);
    _show((v) => v.copyWith(smartRewind: policy));
    final engine = await _engine();
    if (engine != null) return engine.setSmartRewind(policy);
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setSmartRewind(policy);
  }

  /// Turns auto-play of the next book on or off.
  Future<void> setAutoPlayNext({required bool on}) async {
    _show((v) => v.copyWith(autoPlayNext: on));
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setAutoPlayNext(on: on);
  }

  /// Turns the automatic bookmark on play on or off (the engine reads the
  /// store on every start, so nothing else needs telling).
  Future<void> setBookmarkOnPlay({required bool on}) async {
    _show((v) => v.copyWith(bookmarkOnPlay: on));
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setAutoBookmarkOnPlay(on: on);
  }

  /// Turns the automatic bookmark on long skips on or off.
  Future<void> setBookmarkOnSkip({required bool on}) async {
    _show((v) => v.copyWith(bookmarkOnSkip: on));
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setAutoBookmarkOnSkip(on: on);
  }

  /// Turns mixing with other audio on or off, reconfiguring the audio
  /// session when it is running.
  Future<void> setMixWithOthers({required bool on}) async {
    _show((v) => v.copyWith(mixWithOthers: on));
    final session = ref.read(audioSessionControllerProvider.exists)
        ? await ref.read(audioSessionControllerProvider.future)
        : null;
    if (session != null) return session.setMixWithOthers(on: on);
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setMixWithOthers(on: on);
  }

  /// Turns the sleep timer's fade-out on or off (the timer's owner reads the
  /// store when it starts a timer).
  Future<void> setSleepFadeOut({required bool on}) async {
    _show((v) => v.copyWith(sleepFadeOut: on));
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setSleepFadeOut(on: on);
  }

  /// Turns the sleep timer's shake to extend on or off (the timer's owner
  /// reads the store when it starts a timer).
  Future<void> setShakeToExtend({required bool on}) async {
    _show((v) => v.copyWith(shakeToExtend: on));
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setShakeToExtend(on: on);
  }

  /// Saves the sleep timer's auto-activate window (the timer follows the
  /// settings, see `sleepTimerProvider`).
  Future<void> setSleepAutoWindow(SleepTimerWindow window) async {
    _show((v) => v.copyWith(sleepAutoWindow: window));
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setSleepAutoWindow(window);
  }

  /// Turns volume boost on or off (Android; the engine ignores it elsewhere).
  Future<void> setVolumeBoost({required bool on}) async {
    _show((v) => v.copyWith(volumeBoost: on));
    final engine = await _engine();
    if (engine != null) return engine.setVolumeBoost(on: on);
    return (await ref.read(playbackSettingsStoreProvider.future))
        .setVolumeBoost(on: on);
  }
}

/// Ticks when the live engine's skip intervals, smart rewind or boost
/// change, so a widget that reads them from the engine rebuilds.
final playbackSettingsChangesProvider = StreamProvider<int>((ref) async* {
  final engine = await ref.watch(playbackEngineProvider.future);
  var count = 0;
  yield count;
  await for (final _ in engine.settingsChanges) {
    yield ++count;
  }
});
