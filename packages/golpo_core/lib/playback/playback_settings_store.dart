/// Persistence of the global playback settings the engine reads.
library;

import 'playback_speed.dart';
import 'smart_rewind_policy.dart';

/// The global playback settings, kept across restarts.
///
/// Task 1.5 owns the persisted `playback_settings` table and the skip
/// intervals. It should either implement this interface over its table
/// (adding the skip intervals to it) or fold [defaultSpeed], [volumeBoost]
/// and [smartRewind] into its own settings type and adapt the engine's
/// `settings` argument. Volume boost is global (spec: "applies to all books
/// until changed"), not per book.
abstract interface class PlaybackSettingsStore {
  /// The global default speed; 1.0x when never set.
  Future<PlaybackSpeed> defaultSpeed();

  /// Saves [speed] as the global default.
  Future<void> setDefaultSpeed(PlaybackSpeed speed);

  /// Whether volume boost is on; off when never set. The value is kept even
  /// where the platform has no boost (the engine ignores it there).
  Future<bool> volumeBoost();

  /// Saves the boost switch.
  Future<void> setVolumeBoost({required bool on});

  /// The smart rewind policy (enabled and step table); the standard table
  /// when never set.
  Future<SmartRewindPolicy> smartRewind();

  /// Saves [policy].
  Future<void> setSmartRewind(SmartRewindPolicy policy);
}

/// A [PlaybackSettingsStore] in memory, for tests and as the engine's
/// fallback.
final class InMemoryPlaybackSettingsStore implements PlaybackSettingsStore {
  /// Creates a store holding [initial] as the default speed.
  InMemoryPlaybackSettingsStore([PlaybackSpeed initial = PlaybackSpeed.normal])
    : _speed = initial;

  PlaybackSpeed _speed;
  bool _boost = false;
  SmartRewindPolicy _rewind = SmartRewindPolicy.standard();

  @override
  Future<PlaybackSpeed> defaultSpeed() async => _speed;

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) async => _speed = speed;

  @override
  Future<bool> volumeBoost() async => _boost;

  @override
  Future<void> setVolumeBoost({required bool on}) async => _boost = on;

  @override
  Future<SmartRewindPolicy> smartRewind() async => _rewind;

  @override
  Future<void> setSmartRewind(SmartRewindPolicy policy) async =>
      _rewind = policy;
}
