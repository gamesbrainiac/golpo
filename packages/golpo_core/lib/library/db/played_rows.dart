/// The one place that reads and writes the rows of `played_stretches` and
/// `heard_before_answers`. Everything here joins the caller's transaction, and
/// every write needs one.
library;

import 'package:drift/drift.dart';

import '../../src/summaries/played_audio.dart';
import 'library_database.dart';

/// The played stretches of [bookId], in order and apart.
Future<List<PlayedSpan>> readPlayedRows(
  LibraryDatabase db,
  String bookId,
) async => [
  for (final r
      in await (db.select(db.playedStretches)
            ..where((t) => t.bookId.equals(bookId))
            ..orderBy([(t) => OrderingTerm.asc(t.startMs)]))
          .get())
    PlayedSpan(r.startMs, r.endMs),
];

/// Adds [played] to what is stored of [bookId]. A stretch that touches stored
/// ones is joined with them; one that is stored already writes nothing.
Future<void> addPlayedRows(
  LibraryDatabase db,
  String bookId,
  Iterable<PlayedSpan> played,
) async {
  final table = db.playedStretches;
  for (final span in joinPlayed(played)) {
    final near =
        await (db.select(table)..where(
              (t) =>
                  t.bookId.equals(bookId) &
                  t.startMs.isSmallerOrEqualValue(
                    span.endMs + HeardRules.joinMs,
                  ) &
                  t.endMs.isBiggerOrEqualValue(
                    span.startMs - HeardRules.joinMs,
                  ),
            ))
            .get();
    final joined = joinPlayed([
      span,
      for (final r in near) PlayedSpan(r.startMs, r.endMs),
    ]).single;
    if (near.length == 1 && near.single.startMs == joined.startMs) {
      if (near.single.endMs == joined.endMs) continue;
      // The usual case: the stretch that is being played has grown.
      await (db.update(table)..where(
            (t) => t.bookId.equals(bookId) & t.startMs.equals(joined.startMs),
          ))
          .write(PlayedStretchesCompanion(endMs: Value(joined.endMs)));
      continue;
    }
    if (near.isNotEmpty) {
      await (db.delete(table)..where(
            (t) =>
                t.bookId.equals(bookId) &
                t.startMs.isIn([for (final r in near) r.startMs]),
          ))
          .go();
    }
    await db
        .into(table)
        .insert(
          PlayedStretchesCompanion.insert(
            bookId: bookId,
            startMs: joined.startMs,
            endMs: joined.endMs,
          ),
        );
  }
}

/// Removes the played stretches of [bookId].
Future<void> clearPlayedRows(LibraryDatabase db, String bookId) =>
    (db.delete(db.playedStretches)..where((t) => t.bookId.equals(bookId))).go();

/// The stored answer to "Have you heard everything up to here?", or null when
/// [bookId] was not asked about.
Future<bool?> readHeardBefore(LibraryDatabase db, String bookId) async =>
    (await (db.select(
      db.heardBeforeAnswers,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull())?.heard;

/// Stores the answer of [bookId]; null removes it.
Future<void> writeHeardBefore(LibraryDatabase db, String bookId, bool? heard) =>
    heard == null
    ? (db.delete(
        db.heardBeforeAnswers,
      )..where((t) => t.bookId.equals(bookId))).go()
    : db
          .into(db.heardBeforeAnswers)
          .insertOnConflictUpdate(
            HeardBeforeAnswersCompanion.insert(bookId: bookId, heard: heard),
          );
