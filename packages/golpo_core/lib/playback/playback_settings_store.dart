/// Persistence of the global playback settings the engine reads.
library;

import 'playback_speed.dart';

/// The global default speed, kept across restarts.
///
/// Task 1.5 owns the persisted `playback_settings` table and the skip
/// intervals; this is the smallest interface task 1.7 needs. 1.5 should
/// either implement it over its table or fold [defaultSpeed] into its own
/// settings type and adapt the engine's `settings` argument.
abstract interface class PlaybackSettingsStore {
  /// The global default speed; 1.0x when never set.
  Future<PlaybackSpeed> defaultSpeed();

  /// Saves [speed] as the global default.
  Future<void> setDefaultSpeed(PlaybackSpeed speed);
}

/// A [PlaybackSettingsStore] in memory, for tests and as the engine's
/// fallback.
final class InMemoryPlaybackSettingsStore implements PlaybackSettingsStore {
  /// Creates a store holding [initial].
  InMemoryPlaybackSettingsStore([PlaybackSpeed initial = PlaybackSpeed.normal])
    : _speed = initial;

  PlaybackSpeed _speed;

  @override
  Future<PlaybackSpeed> defaultSpeed() async => _speed;

  @override
  Future<void> setDefaultSpeed(PlaybackSpeed speed) async => _speed = speed;
}
