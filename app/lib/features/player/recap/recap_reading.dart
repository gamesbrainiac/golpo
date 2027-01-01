/// Reading a summary aloud from the Recap tab (add-book-summaries task 4.1,
/// design D10).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/recap/recap_jobs.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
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
/// when the text does not say ([speechLanguage]; the model writes in the language of the text).
final recapLanguageProvider = Provider<Future<String> Function(String bookId)>(
  (ref) => (bookId) async {
    final texts = await ref.read(companionTextCompositionProvider.future);
    final link = await texts.service.linkOf(bookId);
    return speechLanguage(link?.language) ??
        ref.read(listeningLanguageProvider);
  },
);

/// The summary that is being read, or that could not be read.
final class RecapReading {
  const RecapReading(this.key, {this.problem, this.language});

  final RecapSummaryKey key;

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
  Future<void> read(RecapSummaryKey key, String text) async {
    final request = _request = Object();
    state = RecapReading(key);
    String? language;
    ReadAloudProblem? problem;
    // Without the summary the tab has no button that stops the voice. Not
    // `ref.listen`: that rests while nobody looks.
    final container = ref.container;
    String? textId;
    final watches = [
      container.listen(recapTextIdProvider(key.$1), (_, next) {
        if (!next.hasValue || _request != request) return;
        if (textId != null && next.value != textId) stop();
        textId ??= next.value;
      }, fireImmediately: true),
      container.listen(recapProvider(key.$1), (_, next) {
        if (_request != request || next.isLoading) return;
        if (next.value case final view? when view.summaryOf(key.$2) == null) {
          stop();
        }
      }),
    ];
    try {
      language = await ref.read(recapLanguageProvider)(key.$1);
      if (_request != request || !ref.mounted) return;
      final readAloud = await ref.read(readAloudProvider.future);
      if (_request != request || !ref.mounted) return;
      problem = await readAloud.read(text, language: language);
    } on Object {
      problem = ReadAloudProblem.failed;
    } finally {
      for (final watch in watches) {
        watch.close();
      }
    }
    if (_request != request || !ref.mounted) return;
    _request = null;
    state = problem == null
        ? null
        : RecapReading(key, problem: problem, language: language);
  }

  /// A new summary of [key] was asked for: ends the reading of the old one.
  void stopFor(RecapSummaryKey key) {
    if (state?.key == key) stop();
  }

  /// The user wants silence (a pause while the voice reads): the book stays
  /// paused. Tells whether something was being read.
  bool silence() {
    final wasReading = ref.mounted && (state?.isReading ?? false);
    if (wasReading) {
      _request = null;
      state = null;
    }
    if (ref.mounted && ref.read(readAloudProvider.exists)) {
      ref.read(readAloudProvider).value?.silence();
    }
    return wasReading;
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
