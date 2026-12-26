// Where the journey `plugin-isolation` reads the player's position from.
library;

import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

import 'smoothness.dart';

/// Samples of the player that is playing now.
abstract interface class AudioProbe {
  /// Whether a gap in the sound would show. False: only the engine's own
  /// account of the position is known.
  bool get seesGaps;

  Future<void> attach();

  Future<AudioSample> sample();

  /// Blocks the player's own playback thread for [time] (only when
  /// [seesGaps]): the output runs empty, for real.
  Future<void> stall(Duration time);
}

/// The Android player itself, through the test copy's own native code
/// (`E2eAudioProbe.kt`): the position the playback thread reported, and the
/// count of empty outputs.
final class NativeAudioProbe implements AudioProbe {
  static const _channel = MethodChannel('me.nafiulis.golpo/e2e_audio_probe');

  @override
  bool get seesGaps => true;

  @override
  Future<void> attach() => _channel.invokeMethod<void>('attach');

  @override
  Future<AudioSample> sample() async {
    final s = (await _channel.invokeMapMethod<String, Object?>('sample'))!;
    return AudioSample(
      clock: Duration(microseconds: s['clockUs']! as int),
      position: Duration(microseconds: s['positionUs']! as int),
      underruns: s['underruns']! as int,
      playing: s['playing']! as bool,
    );
  }

  @override
  Future<void> stall(Duration time) =>
      _channel.invokeMethod<void>('stall', time.inMilliseconds);
}

/// The engine's position, where there is no native probe (the host; iOS
/// until it has one). just_audio computes it from the wall clock between two
/// player events, so it goes on through a gap: it shows a pause, no more.
final class EngineAudioProbe implements AudioProbe {
  EngineAudioProbe(this._engine);

  final PlaybackEngine _engine;
  final _clock = Stopwatch()..start();

  @override
  bool get seesGaps => false;

  @override
  Future<void> attach() async {}

  @override
  Future<AudioSample> sample() async => AudioSample(
    clock: _clock.elapsed,
    position: _engine.state.position,
    playing: _engine.state.status == PlaybackStatus.playing,
  );

  @override
  Future<void> stall(Duration time) => throw UnsupportedError('no probe');
}
