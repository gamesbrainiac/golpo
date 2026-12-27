import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:just_audio/just_audio.dart';

/// The handful of just_audio `AudioPlayer` members [JustAudioBackend] uses,
/// so tests can drive the backend with a scripted player (see
/// `test/platform/audio/fake_player_port.dart`) without a device.
///
/// The event types are just_audio's own ([PlayerEvent], [PlaybackEvent],
/// [ProcessingState], [PlayerException], [PlayerInterruptedException]), so
/// the real port is a pass-through and the fake speaks the same language.
abstract interface class AudioPlayerPort {
  /// Every change of the player's playback event or its `playing` flag.
  Stream<PlayerEvent> get playerEventStream;

  /// The latest playback event: processing state, current item, its
  /// duration and the error code while failed. Read it when an event
  /// arrives rather than trusting the event's payload, which may be stale.
  PlaybackEvent get playbackEvent;

  /// Whether play was requested and not paused (just_audio keeps it true at
  /// the end of the playlist and after an error).
  bool get playing;

  /// The position in the current item, extrapolated while playing.
  Duration get position;

  /// Whether [setBoostGain] can raise the output above full scale.
  bool get supportsBoost;

  /// Replaces the playlist with local [paths] (absolute file paths or
  /// URIs) and loads the item at [initialIndex] at [initialPosition].
  /// Returns the first item's duration. Throws [PlayerException] when it
  /// cannot be loaded and [PlayerInterruptedException] when superseded.
  Future<Duration?> setSources(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
  });

  /// Appends local [paths] after the last item of the playlist without
  /// interrupting playback (gapless: just_audio's `addAudioSources`).
  Future<void> addSources(List<String> paths);

  /// Gives the item at [index] (not the one playing) a new location: the
  /// item is removed and a new one inserted at the same index, which leaves
  /// the playing item and its position untouched.
  Future<void> replaceSourceAt(int index, String path);

  /// Requests playback. Unlike just_audio's `play`, completes as soon as the
  /// request was handed over (not when playback ends).
  void play();

  /// Pauses.
  Future<void> pause();

  /// Seeks to [position] in item [index].
  Future<void> seek(Duration position, {required int index});

  /// Sets the rate; pitch stays natural (see [JustAudioPlayerPort]).
  Future<void> setSpeed(double speed);

  /// Sets the linear gain, 0 to 1.
  Future<void> setVolume(double volume);

  /// Sets the extra gain in decibels above full scale; 0 turns it off. Does
  /// nothing where [supportsBoost] is false.
  Future<void> setBoostGain(double decibels);

  /// Stops and releases the decoders, keeping the player usable.
  Future<void> stop();

  /// Releases the player for good.
  Future<void> dispose();
}

/// Converts a linear gain above 1.0 to the decibels of a loudness enhancer
/// (2.0 is about +6 dB). Zero at or below 1.0.
double boostDecibels(double linear) =>
    linear <= 1.0 ? 0 : 20 * math.log(linear) / math.ln10;

/// The real [AudioPlayerPort] over one just_audio [AudioPlayer].
///
/// - **Gapless multi-file playback**: the book's files are the player's
///   playlist (just_audio 0.10's `setAudioSources`, which replaced the
///   deprecated `ConcatenatingAudioSource`); ExoPlayer and AVQueuePlayer hand
///   over between items without a gap.
/// - **Pitch**: `setSpeed` keeps the pitch on both platforms. On Android
///   just_audio changes only the speed of ExoPlayer's `PlaybackParameters`
///   (pitch stays 1.0, time-stretched by Sonic); on iOS it sets
///   `AVPlayer.rate`, and AVPlayerItem's default time-pitch algorithm
///   preserves pitch (only the varispeed algorithm would not). Never call
///   `setPitch` here.
/// - **Boost** (Android only): an [AndroidLoudnessEnhancer] in the player's
///   [AudioPipeline] (the Android `LoudnessEnhancer` audio effect on the
///   player's audio session). It is enabled only while a gain above 0 dB is
///   set. On iOS just_audio has no effect above full scale.
/// - **Interruptions and activation**: just_audio's built-in handling is
///   off (`handleInterruptions: false`, which also drops its becoming-noisy
///   pause, and `handleAudioSessionActivation: false`), so the player never
///   pauses, resumes, ducks or activates the session by itself. The engine
///   is the single owner: `AudioSessionAdapter` activates the session before
///   each play (through `PlaybackEngine.activateSession`) and
///   `AudioSessionController` turns interruptions and becoming noisy into
///   engine commands. just_audio still applies the session's Android audio
///   attributes to the player (`androidApplyAudioAttributes`).
final class JustAudioPlayerPort implements AudioPlayerPort {
  /// Creates the player. [android] decides whether the loudness enhancer is
  /// attached (it exists only on Android).
  factory JustAudioPlayerPort({required bool android}) {
    final enhancer = android ? AndroidLoudnessEnhancer() : null;
    final player = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      audioPipeline: AudioPipeline(androidAudioEffects: [?enhancer]),
    );
    return JustAudioPlayerPort._(player, enhancer);
  }

  JustAudioPlayerPort._(this._player, this._enhancer);

  final AudioPlayer _player;
  final AndroidLoudnessEnhancer? _enhancer;

  @override
  Stream<PlayerEvent> get playerEventStream => _player.playerEventStream;

  @override
  PlaybackEvent get playbackEvent => _player.playbackEvent;

  @override
  bool get playing => _player.playing;

  @override
  Duration get position => _player.position;

  @override
  bool get supportsBoost => _enhancer != null;

  @override
  Future<Duration?> setSources(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
  }) => _player.setAudioSources(
    [for (final p in paths) sourceFor(p)],
    initialIndex: initialIndex,
    initialPosition: initialPosition,
  );

  /// The just_audio source for [location]: a path, a `file:` URI, or any
  /// other URI (a linked `content:` document, add-library design L6).
  ///
  /// On iOS a file on the device is opened with precise timing (add-playback
  /// design decision 2): without it AVPlayer guesses where a time is in an MP3
  /// with a variable rate, and its clock is wrong from the first seek on. A
  /// stream is not, because the system could then read all of it first.
  @visibleForTesting
  static AudioSource sourceFor(String location) {
    final uri = Uri.tryParse(location);
    if (uri != null && uri.hasScheme && uri.scheme != 'file') {
      return AudioSource.uri(uri);
    }
    final path = uri != null && uri.scheme == 'file'
        ? uri.toFilePath()
        : location;
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      return AudioSource.file(path);
    }
    return ProgressiveAudioSource(
      Uri.file(path),
      options: const ProgressiveAudioSourceOptions(
        darwinAssetOptions: DarwinAssetOptions(
          preferPreciseDurationAndTiming: true,
        ),
      ),
    );
  }

  @override
  Future<void> addSources(List<String> paths) =>
      _player.addAudioSources([for (final p in paths) sourceFor(p)]);

  @override
  Future<void> replaceSourceAt(int index, String path) async {
    await _player.removeAudioSourceAt(index);
    await _player.insertAudioSource(index, sourceFor(path));
  }

  @override
  void play() {
    // just_audio's future completes only when playback stops; errors reach
    // the event stream, so nothing is lost by not awaiting it.
    _player.play().then((_) {}, onError: (Object _) {});
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position, {required int index}) =>
      _player.seek(position, index: index);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setBoostGain(double decibels) async {
    final enhancer = _enhancer;
    if (enhancer == null) return;
    await enhancer.setTargetGain(decibels);
    await enhancer.setEnabled(decibels > 0);
  }

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}
