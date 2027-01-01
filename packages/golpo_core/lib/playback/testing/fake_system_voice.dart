/// A [SystemVoice] that says nothing and is over when the test says so.
library;

import 'dart:async';

import '../../src/summaries/read_aloud.dart';

/// See the library comment.
final class FakeSystemVoice implements SystemVoice {
  /// What was read: the pieces and their language.
  final List<({List<String> pieces, String language})> spoken = [];

  /// Runs when a reading begins.
  void Function()? onSpeak;
  Completer<VoiceOutcome>? _now;

  /// Whether a text is being read.
  bool get isSpeaking => _now != null;

  @override
  Future<VoiceOutcome> speak(List<String> pieces, {required String language}) {
    end(VoiceOutcome.stopped);
    spoken.add((pieces: pieces, language: language));
    onSpeak?.call();
    return (_now = Completer()).future;
  }

  @override
  Future<void> stop() async => end(VoiceOutcome.stopped);

  /// The voice is over.
  void end([VoiceOutcome outcome = VoiceOutcome.finished]) {
    _now?.complete(outcome);
    _now = null;
  }
}
