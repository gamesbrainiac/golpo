// The real player without a sound, for the journeys that play for real on
// somebody's tablet.
library;

import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:just_audio/just_audio.dart' show PlaybackEvent, PlayerEvent;

/// The real player with its volume held at zero: every volume and boost the
/// app asks for is noted and dropped.
final class MutedPlayer implements AudioPlayerPort {
  MutedPlayer(this._real, {this.onCall});

  final AudioPlayerPort _real;

  /// Hears the name of every call that changes what is played.
  final void Function(String name)? onCall;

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
    onCall?.call('setSources');
    await _real.setVolume(0);
    return _real.setSources(
      paths,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<void> addSources(List<String> paths) {
    onCall?.call('addSources');
    return _real.addSources(paths);
  }

  @override
  Future<void> replaceSourceAt(int index, String path) {
    onCall?.call('replaceSourceAt');
    return _real.replaceSourceAt(index, path);
  }

  @override
  void play() {
    onCall?.call('play');
    _real.play();
  }

  @override
  Future<void> pause() {
    onCall?.call('pause');
    return _real.pause();
  }

  @override
  Future<void> seek(Duration position, {required int index}) {
    onCall?.call('seek');
    return _real.seek(position, index: index);
  }

  @override
  Future<void> setSpeed(double speed) {
    onCall?.call('setSpeed');
    return _real.setSpeed(speed);
  }

  @override
  Future<void> setVolume(double volume) {
    onCall?.call('setVolume');
    return _real.setVolume(0);
  }

  @override
  Future<void> setBoostGain(double decibels) async {}
  @override
  Future<void> stop() {
    onCall?.call('stop');
    return _real.stop();
  }

  @override
  Future<void> dispose() => _real.dispose();
}
