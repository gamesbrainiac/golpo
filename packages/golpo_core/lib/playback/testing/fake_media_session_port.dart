/// A recording [MediaSessionPort] that also models what the platform shows.
library;

import '../media_session.dart';

/// Records every published item and state, like a platform media session.
///
/// It models the Android service rule of `audio_service`: the foreground
/// service (which keeps the process and so background audio alive) runs
/// while the published state is [MediaSessionState.playing]; the
/// notification (or iOS card) is shown while the state is
/// [MediaSessionState.visible].
final class FakeMediaSessionPort implements MediaSessionPort {
  /// Every item published, oldest first.
  final List<MediaSessionItem> items = [];

  /// Every state published, oldest first.
  final List<MediaSessionState> states = [];

  /// The current item, or null.
  MediaSessionItem? get item => items.isEmpty ? null : items.last;

  /// The current state, or null.
  MediaSessionState? get state => states.isEmpty ? null : states.last;

  /// Whether the notification or card is shown.
  bool get notificationShown => state?.visible ?? false;

  /// Whether the Android foreground service runs.
  bool get foreground => state?.playing ?? false;

  @override
  void publishItem(MediaSessionItem item) => items.add(item);

  @override
  void publishState(MediaSessionState state) => states.add(state);
}
