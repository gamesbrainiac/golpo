import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart'
    show logCompanionTextProblem;
import 'package:golpo_core/golpo_core.dart';

import 'channel_speech_window_recogniser.dart';

/// The device's own speech recognition (locate-by-listening design D1); tests
/// override it with a `FakeSpeechWindowRecogniser`.
final speechWindowRecogniserProvider = Provider<SpeechWindowRecogniser>(
  (ref) => ChannelSpeechWindowRecogniser(onProblem: logCompanionTextProblem),
);

/// Whether this Android can have listening at all ([listeningOffered]); asked
/// once, on Android only.
final listeningOfferedProvider = FutureProvider<bool>(
  (ref) => listeningOffered(),
);
