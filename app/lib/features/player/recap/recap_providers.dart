/// What the Recap tab reads: the service that makes the summaries, over the
/// companion texts and the listening history of the app, and what there is to
/// show for a book (add-book-summaries design D5 to D8 and D16).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo_core/golpo_core.dart';

final _audioChaptersProvider = FutureProvider<AudioChapterSource>(
  (ref) async => AudioChapterSource(
    LibraryAudioChapterLibrary(
      await ref.watch(libraryRepositoryProvider.future),
    ),
  ),
);

/// Asks and keeps the answer of D16.
final heardBeforeProvider = FutureProvider<HeardBefore>(
  (ref) async => HeardBefore(
    progress: await ref.watch(progressStoreProvider.future),
    audio: await ref.watch(_audioChaptersProvider.future),
  ),
);

/// What was heard of the text of a book, or null for a book without a text.
/// Tests give a text of their own.
final heardTextProvider =
    FutureProvider<Future<HeardText?> Function(String bookId)>((ref) async {
      final texts = await ref.watch(companionTextCompositionProvider.future);
      return HeardTextSource(
        linkOf: texts.service.linkOf,
        opener: texts.opener,
        audio: await ref.watch(_audioChaptersProvider.future),
        matcher: texts.chapterMatcher,
        estimates: ChapterEstimateSource(
          await ref.watch(libraryDatabaseProvider.future),
        ),
        played: await ref.watch(progressStoreProvider.future),
      ).of;
    });

/// The one service of the app, so that summaries are made one at a time.
final summaryServiceProvider = FutureProvider<SummaryService>((ref) async {
  final heardBefore = await ref.watch(heardBeforeProvider.future);
  return SummaryService(
    heardText: await ref.watch(heardTextProvider.future),
    heardBefore: heardBefore.questionFor,
    store: SummaryStore(await ref.watch(libraryDatabaseProvider.future)),
    model: () async {
      // Not in the moment in which the server is still being read.
      await ref.read(aiServerProvider.future);
      return ref.read(summaryModelProvider);
    },
  );
});

/// The id of the text of a book, now and after every change; null without one.
final recapTextIdProvider = StreamProvider.autoDispose.family<String?, String>((
  ref,
  bookId,
) async* {
  final texts = await ref.watch(companionTextCompositionProvider.future);
  Future<String?> now() async => (await texts.service.linkOf(bookId))?.id;
  var last = await now();
  yield last;
  await for (final _ in texts.changes) {
    final next = await now();
    if (next != last) yield last = next;
  }
});

/// The names of the chapters as the listener knows them.
final class RecapTitles {
  const RecapTitles({this.audio, this.text = const []});

  /// By audio chapter; null for one long file, whose only chapter is the book.
  final List<String>? audio;

  /// By text chapter; needed only for one long file.
  final List<String> text;

  /// The title of the audio chapter, or of the text chapter in one long file.
  String of({required int audioChapter, required int textChapter}) {
    final (titles, at) = audio == null
        ? (text, textChapter)
        : (audio!, audioChapter);
    final title = at < titles.length ? titles[at].trim() : '';
    return title.isEmpty ? 'Chapter ${at + 1}' : title;
  }

  String ofPlace(SummaryPlace place) =>
      of(audioChapter: place.audioChapter, textChapter: place.textChapter);

  String ofSection(HeardSection section) =>
      of(audioChapter: section.audioChapter, textChapter: section.textChapter);
}

/// Reads the [RecapTitles] of a book.
final recapTitlesProvider = Provider<Future<RecapTitles> Function(String)>(
  (ref) => (bookId) async {
    final source = await ref.read(_audioChaptersProvider.future);
    final list = await source.chaptersOf(bookId);
    if (list.origin != AudioChapterOrigin.wholeBook) {
      return RecapTitles(audio: [for (final c in list.chapters) c.title]);
    }
    final texts = await ref.read(companionTextCompositionProvider.future);
    final link = await texts.service.linkOf(bookId);
    final opened = link == null ? null : await texts.opener.open(link.id);
    return RecapTitles(
      text: [
        if (opened is CompanionTextOpened)
          for (final c in opened.text.manifest.chapters) c.title,
      ],
    );
  },
);

/// What the tab shows for a book.
final class RecapView {
  const RecapView({
    required this.state,
    required this.titles,
    required this.hasText,
  });

  final RecapState state;
  final RecapTitles titles;

  /// Whether a text is attached, even one that cannot be used.
  final bool hasText;

  /// The stored summary of [subject], and whether there is more since then.
  ({BookSummary summary, bool isEarlier})? summaryOf(SummarySubject subject) {
    final state = this.state;
    if (state is! RecapReady) return null;
    if (state.summaryOf(subject) case final current?) {
      return (summary: current, isEarlier: false);
    }
    final earlier = state.earlier
        .where((s) => s.subject == subject)
        .firstOrNull;
    return earlier == null ? null : (summary: earlier, isEarlier: true);
  }
}

/// The [RecapView] of a book. It reads the heard text, so it is renewed not
/// with every second played but when the chapter changes, when playback starts
/// or stops, when the text changes, and when the tab asks for it.
final recapProvider = FutureProvider.autoDispose.family<RecapView, String>((
  ref,
  bookId,
) async {
  ref.watch(
    playbackStateProvider.select((v) {
      final state = v.value;
      return state?.bookId == bookId
          ? (state!.chapterIndex, state.isPlaying)
          : null;
    }),
  );
  final textId = await ref.watch(recapTextIdProvider(bookId).future);
  final service = await ref.watch(summaryServiceProvider.future);
  final titles = ref.watch(recapTitlesProvider);
  return RecapView(
    state: await service.recap(bookId),
    titles: await titles(bookId),
    hasText: textId != null,
  );
});
