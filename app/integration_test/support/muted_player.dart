// The real player without a sound, for the journeys that play for real on
// somebody's tablet.
library;

import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:just_audio/just_audio.dart' show PlaybackEvent, PlayerEvent;

/// The real player with its volume held at zero: every volume and boost the
/// app asks for is noted and dropped.
final class MutedPlayer implements AudioPlayerPort {
  MutedPlayer(this._real);

  final AudioPlayerPort _real;

  @override
  Stream<PlayerEvent> get playerEventStream => _real.playerEventStream;
  @override
  PlaybackEvent get playbackEvent => _real.playbackEvent;
  @override
  bool get playing => _real.playing;
  @override
  Duration get position => _real.position;
  @override
  bool get supportsBoost => false;

  @override
  Future<Duration?> setSources(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
  }) async {
    await _real.setVolume(0);
    return _real.setSources(
      paths,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<void> addSources(List<String> paths) => _real.addSources(paths);
  @override
  Future<void> replaceSourceAt(int index, String path) =>
      _real.replaceSourceAt(index, path);
  @override
  void play() => _real.play();
  @override
  Future<void> pause() => _real.pause();
  @override
  Future<void> seek(Duration position, {required int index}) =>
      _real.seek(position, index: index);
  @override
  Future<void> setSpeed(double speed) => _real.setSpeed(speed);
  @override
  Future<void> setVolume(double volume) => _real.setVolume(0);
  @override
  Future<void> setBoostGain(double decibels) async {}
  @override
  Future<void> stop() => _real.stop();
  @override
  Future<void> dispose() => _real.dispose();
}
