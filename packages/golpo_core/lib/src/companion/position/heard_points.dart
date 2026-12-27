/// The places in the text that listening found (locate-by-listening task 5.1,
/// design D7): automatic correction points, table `text_heard_points`.
///
/// A row has the shape of a correction point of the user (see
/// `correction_points.dart`: audio chapter index as text, position inside the
/// chapter, counted word and its block) and bends the estimate the same way.
/// The user's own points always win:
///
/// * [HeardPointStore.add] stores nothing that contradicts one of them, and
///   never changes them;
/// * `CorrectionPointStore.add` removes the heard points the new one
///   contradicts, in its transaction;
/// * [mergeAnchors] leaves out any that contradicts one all the same.
///
/// Among themselves the newer one wins ([insertCorrection], same limit per
/// chapter). Everything that discards the user's points of a chapter or a book
/// discards these too; any unlink does, also with "Keep file". They are in no
/// backup, because they can be found again.
library;

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../link/link_types.dart' show TextCorrectionPoint;
import 'correction_points.dart';
import 'word_index.dart';

/// The points an estimate passes through: every one of the user's [own], and
/// each of [heard] that is strictly increasing with all of them (and with the
/// newer heard ones). Without heard points it is [own] itself.
Iterable<TextCorrectionPoint> mergeAnchors(
  Iterable<TextCorrectionPoint> own,
  Iterable<TextCorrectionPoint> heard,
) {
  if (heard.isEmpty) return own;
  final kept = [...own];
  final newestFirst = [...heard]
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  for (final p in newestFirst) {
    if (kept.every((k) => correctionsAgree(k, p))) kept.add(p);
  }
  return kept..sort((a, b) => a.audioMs.compareTo(b.audioMs));
}

/// How [HeardPointStore.add] ended.
enum HeardPointStatus {
  /// The point is stored (or was already there).
  stored,

  /// The point contradicts one the user made: nothing changed.
  contradictsOwn,

  /// The book has no linked text.
  noText,

  /// The chapter has no counted words or the duration is not positive.
  noEstimate,
}

/// What [HeardPointStore.undo] needs to take one [HeardPointStore.add] back.
final class HeardPointUndo {
  const HeardPointUndo._(this.added, this.replaced);

  /// The point that was stored.
  final TextCorrectionPoint added;

  /// The heard points it replaced.
  final List<TextCorrectionPoint> replaced;
}

/// The result of [HeardPointStore.add].
final class HeardPointOutcome {
  const HeardPointOutcome._(this.status, {this.undo});

  /// How it ended.
  final HeardPointStatus status;

  /// Takes the change back; null when nothing changed.
  final HeardPointUndo? undo;
}

/// Reads and writes the places found by listening.
class HeardPointStore {
  /// The store over [db].
  HeardPointStore(this._db) : _own = CorrectionPointStore(_db);

  final LibraryDatabase _db;
  final CorrectionPointStore _own;

  /// The heard points of audio chapter [audioChapter] of [bookId], sorted,
  /// strictly increasing in audio position and word. Empty when the book has
  /// no linked text.
  Future<List<TextCorrectionPoint>> pointsFor(
    String bookId,
    int audioChapter,
  ) async {
    if (!await _linked(bookId)) return const [];
    return _read(bookId, audioChapter);
  }

  /// Stores "at [audioMs] of audio chapter [audioChapter] the narrator is at
  /// counted word [word] of [chapter]", found by listening, in one
  /// transaction. Clamps like `CorrectionPointStore.add`. A point that
  /// contradicts one of the user's own changes nothing; otherwise the heard
  /// points it contradicts go. The user's points are never written.
  Future<HeardPointOutcome> add({
    required String bookId,
    required int audioChapter,
    required int audioMs,
    required int word,
    required BlockWordSpace chapter,
    required int durationMs,
    DateTime? now,
  }) => _db.transaction(() async {
    if (!await _linked(bookId)) {
      return const HeardPointOutcome._(HeardPointStatus.noText);
    }
    if (chapter.totalWords <= 0 || durationMs <= 0 || audioChapter < 0) {
      return const HeardPointOutcome._(HeardPointStatus.noEstimate);
    }
    final w = word.clamp(1, chapter.totalWords);
    final point = TextCorrectionPoint(
      bookId: bookId,
      audioChapterId: audioChapterIdOf(audioChapter),
      audioMs: audioMs.clamp(0, durationMs),
      textBlock: chapter.blockOfWord(w)!,
      wordOffset: w,
      createdAt: _wholeSeconds(now ?? DateTime.now()),
    );
    final own = await _own.pointsFor(bookId, audioChapter);
    if (!own.every((p) => correctionsAgree(p, point))) {
      return const HeardPointOutcome._(HeardPointStatus.contradictsOwn);
    }
    final before = await _read(bookId, audioChapter);
    final after = insertCorrection(before, point);
    if (!after.contains(point) || before.contains(point)) {
      // The same place was already found at this moment.
      return const HeardPointOutcome._(HeardPointStatus.stored);
    }
    final replaced = [
      for (final p in before)
        if (!after.contains(p)) p,
    ];
    for (final p in replaced) {
      await _delete(p);
    }
    await _insert(point);
    return HeardPointOutcome._(
      HeardPointStatus.stored,
      undo: HeardPointUndo._(point, List.unmodifiable(replaced)),
    );
  });

  /// Takes one [add] back, in one transaction: removes exactly the point it
  /// stored and brings back the heard points that point replaced, except any
  /// that contradicts a point made since. Returns false, changing nothing,
  /// when the point is no longer there (the user marked another place, the
  /// chapter's match changed, the text was unlinked, or it was undone).
  Future<bool> undo(HeardPointUndo undo) => _db.transaction(() async {
    final added = undo.added;
    final chapter = audioChapterIndexOf(added.audioChapterId)!;
    if (!(await pointsFor(added.bookId, chapter)).contains(added)) {
      return false;
    }
    await _delete(added);
    final present = [
      ...await _own.pointsFor(added.bookId, chapter),
      ...await _read(added.bookId, chapter),
    ];
    for (final p in undo.replaced) {
      if (present.every((k) => correctionsAgree(k, p))) await _insert(p);
    }
    return true;
  });

  /// Stores [points] again (discarded by a match change that is undone); the
  /// caller has put the chapters' own points back in the same transaction.
  Future<void> putBack(Iterable<TextCorrectionPoint> points) =>
      _db.transaction(() async {
        for (final p in points) {
          await _insert(p);
        }
      });

  Future<bool> _linked(String bookId) async =>
      await (_db.select(
        _db.companionTexts,
      )..where((t) => t.bookId.equals(bookId))).getSingleOrNull() !=
      null;

  Future<void> _delete(TextCorrectionPoint p) =>
      (_db.delete(_db.textHeardPoints)..where(
            (t) =>
                t.bookId.equals(p.bookId) &
                t.audioChapterId.equals(p.audioChapterId) &
                t.audioMs.equals(p.audioMs),
          ))
          .go();

  Future<void> _insert(TextCorrectionPoint p) => _db
      .into(_db.textHeardPoints)
      .insert(
        TextHeardPointsCompanion.insert(
          bookId: p.bookId,
          audioChapterId: p.audioChapterId,
          audioMs: p.audioMs,
          textBlock: p.textBlock,
          wordOffset: p.wordOffset,
          createdAt: p.createdAt,
        ),
        mode: InsertMode.insertOrReplace,
      );

  Future<List<TextCorrectionPoint>> _read(String bookId, int chapter) async {
    final rows =
        await (_db.select(_db.textHeardPoints)
              ..where(
                (t) =>
                    t.bookId.equals(bookId) &
                    t.audioChapterId.equals(audioChapterIdOf(chapter)),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.audioMs)]))
            .get();
    final out = <TextCorrectionPoint>[];
    for (final r in rows) {
      final p = TextCorrectionPoint(
        bookId: r.bookId,
        audioChapterId: r.audioChapterId,
        audioMs: r.audioMs,
        textBlock: r.textBlock,
        wordOffset: r.wordOffset,
        createdAt: r.createdAt.toUtc(),
      );
      if (out.isEmpty || correctionsAgree(out.last, p)) out.add(p);
    }
    return out;
  }
}

/// The database keeps whole seconds; a point is compared with its stored row.
DateTime _wholeSeconds(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
  t.millisecondsSinceEpoch ~/ 1000 * 1000,
  isUtc: true,
);
