import 'package:audio_session/audio_session.dart';

/// The audio session for an audiobook: audio_session's `speech` recipe
/// (iOS category `playback`, so the silent switch does not mute it, mode
/// `spokenAudio`; Android usage `media`, content type `speech`, focus gain
/// `gain`, which stops other apps' audio), with one change: Android ducks
/// for short sounds instead of pausing (`androidWillPauseWhenDucked` false),
/// as the playback-background spec asks ("the volume lowers briefly").
///
/// Mixing with other audio is a later setting (task 3.10 with 2.4).
AudioSessionConfiguration spokenAudioSessionConfiguration() =>
    const AudioSessionConfiguration.speech().copyWith(
      androidWillPauseWhenDucked: false,
    );

/// Configures the shared audio session for spoken audio. [JustAudioBackend]
/// calls it once, at the first load (so never before the first frame).
Future<void> configureSpokenAudioSession() async {
  final session = await AudioSession.instance;
  await session.configure(spokenAudioSessionConfiguration());
}
