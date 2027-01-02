import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_speech/golpo_speech.dart';

/// Every word of a recording with its time, for the maps between audio and text (follow-the-audio design D1). Tests override it
/// with a `FakeWordRecogniser`. Reading it loads nothing.
final wordRecogniserProvider = Provider<WordRecogniser>(
  (ref) => const NativeWordRecogniser(),
);
