/// The store of correction points, "I'm hearing this" (add-companion-texts
/// task 3.18, design D16).
///
/// One row of `text_correction_points` ties an audio position inside ONE
/// audio chapter to a counted word of the text chapter that audio chapter is
/// matched to. No schema change, so the shape is:
///
/// * `audioChapterId` is the audio chapter's INDEX in the player's chapter
///   list as a canonical decimal string (`"5"`, see [audioChapterIdOf]): the
///   same key the match rows use, so a match change finds its points;
/// * `audioMs` is the position inside the chapter, `wordOffset` the counted
///   word, 1-based as `ChapterWordIndex.blockOfWord` and `PositionEstimate`
///   count it, and `textBlock` the block that holds it. The text chapter is
///   not stored: it is the chapter the audio chapter is matched to, and the
///   points go whenever that match changes.
///
/// Per chapter the stored points are strictly increasing in both `audioMs` and
/// `wordOffset` (see [insertCorrection]). A book without a linked text shows
/// no points (rows preserved by an unlink with "Keep file" stay hidden).
///
/// What discards points (all inside the transaction that causes it):
/// the matcher when THAT chapter's text chapter changes (manual edit or
/// re-match), unlink with Delete file, another text taking the link, deleting
/// the audiobook (cascade), a converter version change of the text (word
/// offsets may shift) and [CorrectionPointStore.clearChapter] / `clearBook`.
/// What keeps them: unlink with Keep file (restored on relinking the same
/// text) and edits of OTHER chapters.
///
/// The places found by listening (`heard_points.dart`, table
/// `text_heard_points`) are not corrections by the user: this store never
/// returns them. It removes them where the user's own points decide: a new
/// point drops the heard ones it contradicts, and everything here that
/// discards or clears a chapter or a book does so for both kinds.
library;

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../ingest/limits.dart';
import '../link/link_types.dart' show TextCorrectionPoint;
import 'word_index.dart';

/// The `audioChapterId` stored for audio chapter [index].
String audioChapterIdOf(int index) => '$index';

/// The audio chapter index of a stored id, or null when it is not canonical.
int? audioChapterIndexOf(String id) {
  if (id.isEmpty || id.length > 9 || id.startsWith('0') && id.length > 1) {
    return null;
  }
  return int.tryParse(id);
}

/// Whether [a] and [b] can both stay: strictly increasing in both axes.
bool correctionsAgree(TextCorrectionPoint a, TextCorrectionPoint b) =>
    (a.audioMs < b.audioMs && a.wordOffset < b.wordOffset) ||
    (a.audioMs > b.audioMs && a.wordOffset > b.wordOffset);

/// [existing] (one chapter's points) with [added] inserted: every point that
/// contradicts it (later audio with an earlier or equal word, earlier audio
/// with a later or equal word, or the same audio position) is removed, then
/// the oldest points go until at most [cap] remain ([added] never goes).
/// Sorted by audio position. A point equal to [added] in position and word is
/// kept as it was.
///
/// Example: points (10:00 -> word 30), (20:00 -> 60) and a new
/// (15:00 -> 70): the 20:00 point contradicts it (later audio, earlier word)
/// and goes; the result is (10:00 -> 30), (15:00 -> 70).
List<TextCorrectionPoint> insertCorrection(
  List<TextCorrectionPoint> existing,
  TextCorrectionPoint added, {
  int cap = CompanionTextLimits.maxCorrectionPointsPerChapter,
}) {
  for (final p in existing) {
    if (p.audioMs == added.audioMs && p.wordOffset == added.wordOffset) {
      return [...existing]..sort((a, b) => a.audioMs.compareTo(b.audioMs));
    }
  }
  final kept = [
    for (final p in existing)
      if (correctionsAgree(p, added)) p,
  ];
  while (kept.length + 1 > cap && kept.isNotEmpty) {
    var oldest = 0;
    for (var i = 1; i < kept.length; i++) {
      if (kept[i].createdAt.isBefore(kept[oldest].createdAt)) oldest = i;
    }
    kept.removeAt(oldest);
  }
  return [...kept, added]..sort((a, b) => a.audioMs.compareTo(b.audioMs));
}

/// How [CorrectionPointStore.add] ended.
enum CorrectionStatus {
  /// The point is stored (or was already there).
  stored,

  /// The book has no linked text.
  noText,

  /// The chapter has no counted words or the duration is not positive: there
  /// is nothing to point at.
  noEstimate,
}

/// The result of [CorrectionPointStore.add].
final class CorrectionOutcome {
  /// An outcome.
  const CorrectionOutcome(
    this.status, {
    this.points = const [],
    this.removed = const [],
  });

  /// How it ended.
  final CorrectionStatus status;

  /// The chapter's points after the call, sorted, strictly monotonic.
  final List<TextCorrectionPoint> points;

  /// The points the new one replaced or dropped for the cap.
  final List<TextCorrectionPoint> removed;
}

/// Reads and writes the correction points of books.
class CorrectionPointStore {
  /// The store over [db].
  CorrectionPointStore(this._db);

  final LibraryDatabase _db;

  /// The points of audio chapter [audioChapter] of [bookId], sorted by audio
  /// position, strictly increasing in audio position and word. Empty when
  /// the book has no linked text. Rows that break monotonicity (not
  /// possible through this store) are left out.
  Future<List<TextCorrectionPoint>> pointsFor(
    String bookId,
    int audioChapter,
  ) async {
    if (!await _linked(bookId)) return const [];
    return _read(bookId, audioChapter);
  }

  /// [pointsFor] as a stream: emits again whenever the rows change.
  Stream<List<TextCorrectionPoint>> watch(String bookId, int audioChapter) =>
      (_db.select(_db.textCorrectionPoints)..where(
            (t) =>
                t.bookId.equals(bookId) &
                t.audioChapterId.equals(audioChapterIdOf(audioChapter)),
          ))
          .watch()
          .asyncMap((_) => pointsFor(bookId, audioChapter));

  /// How many points each audio chapter of [bookId] has now, the user's own
  /// and those found by listening together, by audio chapter index (chapters
  /// without points are absent): emits the current
  /// counts, then again whenever the rows change. Empty when the book has no
  /// linked text. The clear actions name these numbers.
  Stream<Map<int, int>> watchCounts(String bookId) => _db
      .customSelect(
        'SELECT audio_chapter_id AS chapter, COUNT(*) AS points FROM ('
        'SELECT audio_chapter_id FROM text_correction_points '
        'WHERE book_id = ?1 UNION ALL '
        'SELECT audio_chapter_id FROM text_heard_points '
        'WHERE book_id = ?1) GROUP BY audio_chapter_id',
        variables: [Variable.withString(bookId)],
        readsFrom: {_db.textCorrectionPoints, _db.textHeardPoints},
      )
      .watch()
      .asyncMap((rows) async {
        if (!await _linked(bookId)) return const <int, int>{};
        final counts = <int, int>{};
        for (final row in rows) {
          final index = audioChapterIndexOf(row.read<String>('chapter'));
          if (index != null) counts[index] = row.read<int>('points');
        }
        return counts;
      });

  /// Adds the point "at [audioMs] of audio chapter [audioChapter] the
  /// narrator is at counted word [word] of [chapter]" with contradiction
  /// replacement, in one transaction; places found by listening that
  /// contradict it go too. [audioMs] is clamped to
  /// `[0, durationMs]` and [word] to `[1, chapter.totalWords]`. Repeating a
  /// call changes nothing.
  Future<CorrectionOutcome> add({
    required String bookId,
    required int audioChapter,
    required int audioMs,
    required int word,
    required BlockWordSpace chapter,
    required int durationMs,
    DateTime? now,
  }) => _db.transaction(() async {
    if (!await _linked(bookId)) {
      return const CorrectionOutcome(CorrectionStatus.noText);
    }
    if (chapter.totalWords <= 0 || durationMs <= 0 || audioChapter < 0) {
      return const CorrectionOutcome(CorrectionStatus.noEstimate);
    }
    final ms = audioMs.clamp(0, durationMs);
    final w = word.clamp(1, chapter.totalWords);
    final id = audioChapterIdOf(audioChapter);
    final point = TextCorrectionPoint(
      bookId: bookId,
      audioChapterId: id,
      audioMs: ms,
      textBlock: chapter.blockOfWord(w)!,
      wordOffset: w,
      createdAt: (now ?? DateTime.now()).toUtc(),
    );
    final before = await _read(bookId, audioChapter);
    final after = insertCorrection(before, point);
    final removed = [
      for (final p in before)
        if (!after.contains(p)) p,
    ];
    for (final p in removed) {
      await (_db.delete(_db.textCorrectionPoints)..where(
            (t) =>
                t.bookId.equals(bookId) &
                t.audioChapterId.equals(id) &
                t.audioMs.equals(p.audioMs),
          ))
          .go();
    }
    if (!before.any(_same(point))) {
      await _db
          .into(_db.textCorrectionPoints)
          .insert(
            TextCorrectionPointsCompanion.insert(
              bookId: bookId,
              audioChapterId: id,
              audioMs: ms,
              textBlock: point.textBlock,
              wordOffset: w,
              createdAt: point.createdAt,
            ),
            mode: InsertMode.insertOrReplace,
          );
    }
    await _dropHeardAgainst(point);
    return CorrectionOutcome(
      CorrectionStatus.stored,
      points: await _read(bookId, audioChapter),
      removed: removed,
    );
  });

  /// Removes the heard points of the chapter that contradict [own].
  Future<void> _dropHeardAgainst(TextCorrectionPoint own) =>
      (_db.delete(_db.textHeardPoints)..where(
            (t) =>
                t.bookId.equals(own.bookId) &
                t.audioChapterId.equals(own.audioChapterId) &
                ((t.audioMs.isSmallerThanValue(own.audioMs) &
                            t.wordOffset.isSmallerThanValue(own.wordOffset)) |
                        (t.audioMs.isBiggerThanValue(own.audioMs) &
                            t.wordOffset.isBiggerThanValue(own.wordOffset)))
                    .not(),
          ))
          .go();

  bool Function(TextCorrectionPoint) _same(TextCorrectionPoint a) =>
      (p) => p.audioMs == a.audioMs && p.wordOffset == a.wordOffset;

  /// Removes the points of one audio chapter, those found by listening too;
  /// returns how many went.
  Future<int> clearChapter(String bookId, int audioChapter) =>
      discardChapters(bookId, [audioChapter]);

  /// Removes the points of the given audio chapters, those found by listening
  /// too (the matcher's hook for chapters whose match changed); returns how
  /// many went. Joins the
  /// caller's transaction when there is one.
  Future<int> discardChapters(String bookId, Iterable<int> audioChapters) =>
      _db.transaction(() async {
        var n = 0;
        for (final c in audioChapters.toSet()) {
          n +=
              await (_db.delete(_db.textCorrectionPoints)..where(
                    (t) =>
                        t.bookId.equals(bookId) &
                        t.audioChapterId.equals(audioChapterIdOf(c)),
                  ))
                  .go();
          n +=
              await (_db.delete(_db.textHeardPoints)..where(
                    (t) =>
                        t.bookId.equals(bookId) &
                        t.audioChapterId.equals(audioChapterIdOf(c)),
                  ))
                  .go();
        }
        return n;
      });

  /// Removes the points of the given audio chapters and returns the user's
  /// own, so that [putBack] can undo it. Those found by listening go too and
  /// are not returned.
  Future<List<TextCorrectionPoint>> takeChapters(
    String bookId,
    Iterable<int> audioChapters,
  ) => _db.transaction(() async {
    final chapters = audioChapters.toSet();
    final taken = [for (final c in chapters) ...await _read(bookId, c)];
    await discardChapters(bookId, chapters);
    return taken;
  });

  /// Replaces the points of the given audio chapters with [points] (taken by
  /// [takeChapters]); those found by listening meanwhile go.
  Future<void> putBack(
    String bookId,
    Iterable<int> audioChapters,
    List<TextCorrectionPoint> points,
  ) => _db.transaction(() async {
    await discardChapters(bookId, audioChapters);
    for (final p in points) {
      await _db
          .into(_db.textCorrectionPoints)
          .insert(
            TextCorrectionPointsCompanion.insert(
              bookId: bookId,
              audioChapterId: p.audioChapterId,
              audioMs: p.audioMs,
              textBlock: p.textBlock,
              wordOffset: p.wordOffset,
              createdAt: p.createdAt,
            ),
          );
    }
  });

  /// Removes every point of [bookId], those found by listening too; returns
  /// how many went.
  Future<int> clearBook(String bookId) => _db.transaction(
    () async =>
        await (_db.delete(
          _db.textCorrectionPoints,
        )..where((t) => t.bookId.equals(bookId))).go() +
        await (_db.delete(
          _db.textHeardPoints,
        )..where((t) => t.bookId.equals(bookId))).go(),
  );

  Future<bool> _linked(String bookId) async =>
      await (_db.select(
        _db.companionTexts,
      )..where((t) => t.bookId.equals(bookId))).getSingleOrNull() !=
      null;

  Future<List<TextCorrectionPoint>> _read(String bookId, int chapter) async {
    final rows =
        await (_db.select(_db.textCorrectionPoints)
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
        createdAt: r.createdAt,
      );
      if (out.isEmpty || correctionsAgree(out.last, p)) out.add(p);
    }
    return out;
  }
}

/// Discards correction points of texts whose converter version changed.
extension CorrectionPointDiscard on LibraryDatabase {
  /// Removes the points of both kinds of every audiobook that is linked to
  /// [textId] or has it preserved. Word offsets are counted words of the converted text, so
  /// a new converter version (or counting rules) may shift them.
  Future<void> dropCorrectionPointsOfText(String textId) => transaction(
    () async {
      for (final table in <TableInfo<Table, Object?>>[
        textCorrectionPoints,
        textHeardPoints,
      ]) {
        await customUpdate(
          'DELETE FROM ${table.actualTableName} WHERE book_id IN ('
          'SELECT book_id FROM companion_texts WHERE id = ? '
          'AND book_id IS NOT NULL UNION '
          'SELECT substr(key, 21) FROM settings '
          "WHERE key LIKE 'companion.preserved.%' AND value = ?)",
          variables: [Variable.withString(textId), Variable.withString(textId)],
          updates: {table},
        );
      }
    },
  );
}
