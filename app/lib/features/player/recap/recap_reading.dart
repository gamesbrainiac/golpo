/// Reading a summary aloud from the Recap tab (add-book-summaries task 4.1,
/// design D10).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/platform/read_aloud/channel_system_voice.dart';
import 'package:golpo_core/golpo_core.dart';

/// The rules between the voice, the book and the sound of the device.
final readAloudProvider = FutureProvider<ReadAloud>((ref) async {
  // Started, so that the session has the user's choice about mixing.
  final sound = await ref.watch(audioSessionControllerProvider.future);
  final readAloud = ReadAloud(
    engine: await ref.watch(playbackEngineProvider.future),
    voice: ref.watch(systemVoiceProvider),
    session: ref.watch(audioSessionPortProvider),
    mixesWithOthers: () => sound?.mixWithOthers ?? false,
  );
  ref.onDispose(() => unawaited(readAloud.dispose()));
  return readAloud;
});

/// The language of the summaries of a book: that of its text, or of the app
/// when the text does not say (the model writes in the language of the text).
final recapLanguageProvider = Provider<Future<String> Function(String bookId)>(
  (ref) => (bookId) async {
    final texts = await ref.read(companionTextCompositionProvider.future);
    final language = (await texts.service.linkOf(bookId))?.language?.trim();
    return language == null || language.isEmpty
        ? ref.read(listeningLanguageProvider)
        : language;
  },
);

/// The summary that is being read, or that could not be read.
final class RecapReading {
  const RecapReading(this.key, {this.problem, this.language});

  final RecapKey key;

  /// Null while it is being read.
  final ReadAloudProblem? problem;

  /// The language that was looked for.
  final String? language;

  bool get isReading => problem == null;
}

/// See the library comment.
final recapReadingProvider = NotifierProvider<RecapReader, RecapReading?>(
  RecapReader.new,
);

/// See the library comment.
class RecapReader extends Notifier<RecapReading?> {
  /// The newest request; one that is older changes nothing any more.
  Object? _request;

  @override
  RecapReading? build() => null;

  /// Reads [text], the summary of [key], in place of any other.
  Future<void> read(RecapKey key, String text) async {
    final request = _request = Object();
    state = RecapReading(key);
    String? language;
    ReadAloudProblem? problem;
    try {
      language = await ref.read(recapLanguageProvider)(key.$1);
      if (_request != request || !ref.mounted) return;
      final readAloud = await ref.read(readAloudProvider.future);
      if (_request != request || !ref.mounted) return;
      problem = await readAloud.read(text, language: language);
    } on Object {
      problem = ReadAloudProblem.failed;
    }
    if (_request != request || !ref.mounted) return;
    _request = null;
    state = problem == null
        ? null
        : RecapReading(key, problem: problem, language: language);
  }

  /// Ends the reading, or takes away why there was none.
  void stop() {
    if (!ref.mounted || state == null) return;
    _request = null;
    state = null;
    if (ref.read(readAloudProvider.exists)) {
      unawaited(ref.read(readAloudProvider).value?.stop());
    }
  }
}
