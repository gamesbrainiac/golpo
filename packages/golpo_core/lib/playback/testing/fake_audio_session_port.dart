/// A scripted [AudioSessionPort] that also models other apps' audio.
library;

import 'dart:async';

import '../audio_session.dart';

/// Where the fake's sound goes; only for describing scenarios.
enum FakeOutput {
  /// The phone's own speaker.
  speaker,

  /// Wired headphones.
  wiredHeadphones,

  /// A Bluetooth headset.
  bluetooth,
}

/// A platform audio session for tests. Tests raise the platform's events
/// ([beginInterruption], [endInterruption], [disconnectOutput]) and read
/// what Golpo asked of it ([configurations], [activations]).
///
/// It models the rule of the "Silent switch and mixing" requirement: an
/// activation stops other apps' audio ([otherAudioPlaying] becomes false)
/// unless the session is configured to mix with others. And, like Android,
/// another media app taking focus is reported as a permanent loss
/// ([otherAppTakesFocus]) whatever the configuration: ignoring it while
/// mixing is the controller's decision.
final class FakeAudioSessionPort implements AudioSessionPort {
  final _events = StreamController<AudioSessionEvent>.broadcast(sync: true);

  /// Every configuration applied, oldest first.
  final List<AudioSessionSettings> configurations = [];

  /// How many times the session was activated (including refusals).
  int activations = 0;

  /// When true, [activate] reports a refusal (a call holds the audio).
  bool refuseActivation = false;

  /// Whether another app's audio (music) is playing.
  bool otherAudioPlaying = false;

  /// Where the sound goes.
  FakeOutput output = FakeOutput.speaker;

  /// The configuration in effect (the default before any [configure]).
  AudioSessionSettings get settings => configurations.isEmpty
      ? const AudioSessionSettings()
      : configurations.last;

  @override
  Stream<AudioSessionEvent> get events => _events.stream;

  @override
  Future<void> configure(AudioSessionSettings settings) async =>
      configurations.add(settings);

  @override
  Future<bool> activate() async {
    activations++;
    if (refuseActivation) return false;
    if (!settings.mixWithOthers) otherAudioPlaying = false;
    return true;
  }

  /// The platform reports that an interruption of [kind] began.
  void beginInterruption(InterruptionKind kind) =>
      _events.add(InterruptionBegan(kind));

  /// The platform reports that an interruption ended; [kind] `pause` allows
  /// resuming.
  void endInterruption(InterruptionKind kind) =>
      _events.add(InterruptionEnded(kind));

  /// Another app starts music and takes the audio focus for good.
  void otherAppTakesFocus() {
    otherAudioPlaying = true;
    beginInterruption(InterruptionKind.unknown);
  }

  /// The current headphones or headset go away: the platform reports
  /// becoming noisy and the sound would move to the speaker.
  void disconnectOutput() {
    output = FakeOutput.speaker;
    _events.add(const BecomingNoisy());
  }

  /// Headphones or a headset come back. Platforms report no audio session
  /// event for that (only a device change, which the controller ignores).
  void connectOutput(FakeOutput to) => output = to;

  /// Closes the event stream.
  Future<void> close() => _events.close();
}
