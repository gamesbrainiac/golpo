/// The platform audio session as the playback domain sees it: interruptions
/// (audio focus), the becoming-noisy signal and the session configuration.
library;

/// What an interruption asks for. The names follow the platforms'
/// (audio_session's) vocabulary.
enum InterruptionKind {
  /// A transient loss: a phone call, an alarm, a voice assistant (Android
  /// `AUDIOFOCUS_LOSS_TRANSIENT`, every iOS interruption). On its end the
  /// system says whether resuming is allowed.
  pause,

  /// A short sound asks the others to lower their volume (Android
  /// `AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK`, for example a notification).
  duck,

  /// A loss with no promise of an end: on Android another media app took
  /// focus permanently (`AUDIOFOCUS_LOSS`); on iOS the end of an
  /// interruption that does not allow resuming.
  unknown,
}

/// Something the platform audio session reports.
sealed class AudioSessionEvent {
  const AudioSessionEvent();
}

/// An interruption began.
final class InterruptionBegan extends AudioSessionEvent {
  /// Creates the event.
  const InterruptionBegan(this.kind);

  /// What the interruption asks for.
  final InterruptionKind kind;

  @override
  String toString() => 'InterruptionBegan(${kind.name})';
}

/// An interruption ended.
final class InterruptionEnded extends AudioSessionEvent {
  /// Creates the event.
  const InterruptionEnded(this.kind);

  /// [InterruptionKind.pause]: the system allows resuming (Android regained
  /// focus after a transient loss; iOS `shouldResume`).
  /// [InterruptionKind.duck]: the short sound is over.
  /// [InterruptionKind.unknown]: ended without permission to resume.
  final InterruptionKind kind;

  /// Whether the system allows playback to resume by itself.
  bool get shouldResume => kind == InterruptionKind.pause;

  @override
  String toString() => 'InterruptionEnded(${kind.name})';
}

/// The current output went away (wired headphones unplugged, a Bluetooth
/// output disconnected): Android `ACTION_AUDIO_BECOMING_NOISY`, iOS route
/// change `oldDeviceUnavailable`.
final class BecomingNoisy extends AudioSessionEvent {
  /// Creates the event.
  const BecomingNoisy();

  @override
  String toString() => 'BecomingNoisy()';
}

/// How the session is configured. Audiobook audio always uses the iOS
/// `playback` category (so the ring/silent switch never mutes it) with the
/// spoken-audio mode, and Android media usage with speech content.
final class AudioSessionSettings {
  /// Creates settings.
  const AudioSessionSettings({this.mixWithOthers = false});

  /// Whether other apps' audio keeps playing when a book starts (iOS
  /// category option `mixWithOthers`; on Android a "may duck" focus request
  /// instead of a full one). Off by default: playing a book stops other
  /// apps' audio.
  final bool mixWithOthers;

  @override
  bool operator ==(Object other) =>
      other is AudioSessionSettings && other.mixWithOthers == mixWithOthers;

  @override
  int get hashCode => mixWithOthers.hashCode;

  @override
  String toString() => 'AudioSessionSettings(mixWithOthers: $mixWithOthers)';
}

/// The platform audio session. Implemented over audio_session in the app
/// and by `FakeAudioSessionPort` in tests.
abstract interface class AudioSessionPort {
  /// Interruptions and becoming-noisy signals, in the order they happen.
  Stream<AudioSessionEvent> get events;

  /// Applies [settings] (also when the session is already active, so a
  /// changed setting takes effect at once).
  Future<void> configure(AudioSessionSettings settings);

  /// Activates the session (iOS `setActive(true)`, Android audio focus
  /// request) before sound starts. Returns false when the system refuses,
  /// for example during a phone call; never throws.
  Future<bool> activate();
}
