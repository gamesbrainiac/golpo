import 'package:audio_session/audio_session.dart';

/// The audio session for an audiobook: audio_session's `speech` recipe
/// (iOS category `playback`, so the silent switch does not mute it, mode
/// `spokenAudio`; Android usage `media`, content type `speech`, focus gain
/// `gain`, which stops other apps' audio), with one change: Android ducks
/// for short sounds instead of pausing (`androidWillPauseWhenDucked` false),
/// as the playback-background spec asks ("the volume lowers briefly").
/// Android does not duck speech players by itself, so the duck request
/// reaches Golpo, which lowers the volume (`AudioSessionController`).
///
/// With [mixWithOthers] (the "mixing with other audio" setting) other apps'
/// audio keeps playing: iOS adds the category option `mixWithOthers` (the
/// category stays `playback`, so the silent switch still does not mute the
/// book), and Android asks for `gainTransientMayDuck` focus, so other apps
/// lower their volume instead of stopping.
AudioSessionConfiguration spokenAudioSessionConfiguration({
  bool mixWithOthers = false,
}) => const AudioSessionConfiguration.speech().copyWith(
  androidWillPauseWhenDucked: false,
  avAudioSessionCategoryOptions: mixWithOthers
      ? AVAudioSessionCategoryOptions.mixWithOthers
      : AVAudioSessionCategoryOptions.none,
  androidAudioFocusGainType: mixWithOthers
      ? AndroidAudioFocusGainType.gainTransientMayDuck
      : AndroidAudioFocusGainType.gain,
);

/// Configures the shared audio session for spoken audio, without mixing.
/// The default of `JustAudioBackend` where no `AudioSessionAdapter` owns
/// the session; in the app the adapter configures it instead.
Future<void> configureSpokenAudioSession() async {
  final session = await AudioSession.instance;
  await session.configure(spokenAudioSessionConfiguration());
}
