/// What the platform the engine runs on can do.
library;

/// Platform capabilities handed to the engine at construction.
///
/// The engine never applies a feature the platform lacks and reports it as
/// unavailable, so the UI hides the setting.
final class PlaybackCapabilities {
  /// Creates capabilities; nothing is supported unless stated.
  const PlaybackCapabilities({this.supportsVolumeBoost = false});

  /// Android: the backend can raise output above 1.0 (loudness enhancer).
  static const android = PlaybackCapabilities(supportsVolumeBoost: true);

  /// iOS: no boost, the setting is not shown.
  static const ios = PlaybackCapabilities();

  /// Whether a volume boost setting is offered and applied.
  final bool supportsVolumeBoost;

  @override
  bool operator ==(Object other) =>
      other is PlaybackCapabilities &&
      other.supportsVolumeBoost == supportsVolumeBoost;

  @override
  int get hashCode => supportsVolumeBoost.hashCode;

  @override
  String toString() => 'PlaybackCapabilities(boost: $supportsVolumeBoost)';
}
