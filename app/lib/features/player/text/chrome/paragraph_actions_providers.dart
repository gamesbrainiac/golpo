import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';

// What the paragraph action sheet needs of the app (add-companion-texts task
// 3.22): the engine's position API for "Listen from about here", the audio
// chapter facts the inverse estimate needs, and the correction point store.
// Each is a provider tests replace.

/// The facts of one audio chapter that its estimate is built from.
final class AudioChapterFacts {
  /// Facts of a chapter.
  const AudioChapterFacts({required this.durationMs, required this.origin});

  /// The chapter's length in milliseconds.
  final int durationMs;

  /// Whether the chapters are the book's own, one per file or the whole book.
  final AudioChapterOrigin origin;
}

/// Playback as the paragraph actions use it (a seam: the engine itself cannot
/// be faked).
abstract interface class ParagraphActionsPort {
  /// The id of the book the engine has loaded, or null.
  Future<String?> loadedBookId();

  /// The facts of audio chapter [index] of the loaded book, or null.
  Future<AudioChapterFacts?> chapterFacts(int index);

  /// Moves the audio to [ms] inside audio chapter [index] through the
  /// engine's position API (`PlaybackEngine.seek`), which keeps the play or
  /// pause state.
  Future<void> seekInChapter(int index, int ms);
}

/// The port over the real engine: [PlaybackEngine.seek], nothing else.
final paragraphActionsPortProvider = Provider<ParagraphActionsPort>(
  _EngineParagraphActionsPort.new,
);

final class _EngineParagraphActionsPort implements ParagraphActionsPort {
  _EngineParagraphActionsPort(this._ref);

  final Ref _ref;

  @override
  Future<String?> loadedBookId() async =>
      (await _ref.read(playbackEngineProvider.future)).state.bookId;

  @override
  Future<AudioChapterFacts?> chapterFacts(int index) async {
    final timeline = (await _ref.read(playbackEngineProvider.future))
        .state
        .timeline;
    if (timeline == null || index < 0 || index >= timeline.chapters.length) {
      return null;
    }
    final chapter = timeline.chapters[index];
    final origin = !timeline.usesFallbackChapters
        ? AudioChapterOrigin.metadata
        : timeline.fileCount > 1
        ? AudioChapterOrigin.files
        : AudioChapterOrigin.wholeBook;
    return AudioChapterFacts(
      durationMs: (chapter.end - chapter.start).inMilliseconds,
      origin: origin,
    );
  }

  @override
  Future<void> seekInChapter(int index, int ms) async {
    final engine = await _ref.read(playbackEngineProvider.future);
    final timeline = engine.state.timeline;
    if (timeline == null || index < 0 || index >= timeline.chapters.length) {
      return;
    }
    await engine.seek(
      timeline.chapters[index].start + Duration(milliseconds: ms),
    );
  }
}

/// The correction points of the library database.
final correctionPointStoreProvider = FutureProvider<CorrectionPointStore>(
  (ref) async =>
      CorrectionPointStore(await ref.read(libraryDatabaseProvider.future)),
);

/// The estimates of the library database (for the chapter a paragraph is
/// listened from, which may not be the one playing).
final chapterEstimateSourceProvider = FutureProvider<ChapterEstimateSource>(
  (ref) async =>
      ChapterEstimateSource(await ref.read(libraryDatabaseProvider.future)),
);

/// How many correction points each audio chapter of a book has, by audio
/// chapter index; the clear actions name these counts and are off when they
/// are zero. Watched by the reader so the sheet can answer at once.
final correctionCountsProvider = StreamProvider.family<Map<int, int>, String>((
  ref,
  bookId,
) async* {
  // Without a library (the store cannot open, or the scope ended while it
  // was loading) there is nothing to clear: no counts, never an error.
  final CorrectionPointStore store;
  try {
    store = await ref.watch(correctionPointStoreProvider.future);
  } on Object {
    yield const <int, int>{};
    return;
  }
  yield* store.watchCounts(bookId);
});
