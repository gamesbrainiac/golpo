/// Chapter matches, manual match rows, correction points and the reading
/// position that outlive an unlink with "Keep file" (add-companion-texts
/// task 1.26; owner decision of 2026-12-21).
///
/// No schema change: the three derived tables are keyed by audiobook only
/// (`book_id`, with `ON DELETE CASCADE` to `items`), so while the text is
/// unlinked its rows simply stay where they are. What makes them belong to
/// ONE text is a marker row in the key/value `settings` table:
/// `companion.preserved.<book id>` = the text id. A book has at most one
/// marker, so at most one preserved set.
///
/// Invariant: a book has a marker only while it has NO linked text. Every
/// path that gives the book another text, deletes the text's file or deletes
/// the audiobook removes the marker and, except for a restoring relink, the
/// rows, in the same transaction as the row change that causes it. The
/// audiobook's own deletion drops the rows through the foreign key cascade
/// and the marker through the repository's settings clean-up.
///
/// Places found by listening (`text_heard_points`) are never preserved: they
/// can be found again, so any unlink removes them. Neither are the summaries
/// (`book_summaries`) and the names found in the text (`chapter_names`,
/// `joined_names`), nor the maps between audio and text with the words heard
/// for them (`audio_text_map_books` and what hangs on it): they can be made
/// again.
///
/// Readers of the three tables (group 3 of the change) MUST go through the
/// book's link: a book without a linked text has no matches to show even
/// when preserved rows exist.
library;

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';

/// Prefix of the marker keys in `settings`.
const String preservedMarkerPrefix = 'companion.preserved.';

/// The marker key of [bookId].
String preservedMarkerKey(String bookId) => '$preservedMarkerPrefix$bookId';

/// Helpers for the preserved rows; every method must run inside the
/// caller's transaction when it is part of a link change.
extension PreservedBookData on LibraryDatabase {
  /// The text whose rows are preserved for [bookId], or null.
  Future<String?> preservedTextOf(String bookId) async {
    final row =
        await (select(settings)
              ..where((t) => t.key.equals(preservedMarkerKey(bookId))))
            .getSingleOrNull();
    return row?.value;
  }

  /// Removes the places found by listening of [bookId].
  Future<void> dropHeardPoints(String bookId) =>
      (delete(textHeardPoints)..where((t) => t.bookId.equals(bookId))).go();

  /// Removes the summaries of [bookId] and its people and places, which go
  /// with its text.
  Future<void> dropSummaries(String bookId) async {
    await (delete(bookSummaries)..where((t) => t.bookId.equals(bookId))).go();
    await (delete(chapterNameRows)..where((t) => t.bookId.equals(bookId))).go();
    await (delete(joinedNameRows)..where((t) => t.bookId.equals(bookId))).go();
  }

  /// Removes the maps between audio and text of [bookId] and the words heard
  /// for them; the tables below go by their cascades.
  Future<void> dropAudioTextMaps(String bookId) =>
      (delete(audioTextMapBooks)..where((t) => t.bookId.equals(bookId))).go();

  /// Records that the rows of [bookId] now belong to the unlinked [textId].
  Future<void> markPreserved(String bookId, String textId) => into(settings)
      .insertOnConflictUpdate(
        SettingsCompanion.insert(
          key: preservedMarkerKey(bookId),
          value: textId,
        ),
      );

  /// Removes the marker of [bookId] only (the rows stay: a restoring relink).
  Future<void> clearPreservedMarker(String bookId) => (delete(
    settings,
  )..where((t) => t.key.equals(preservedMarkerKey(bookId)))).go();

  /// Removes the matches, reading position, correction points (both kinds),
  /// summaries and audio maps of [bookId] and its marker.
  Future<void> dropBookDerivedData(String bookId) async {
    await (delete(
      textChapterMatches,
    )..where((t) => t.bookId.equals(bookId))).go();
    await (delete(
      textReadingPositions,
    )..where((t) => t.bookId.equals(bookId))).go();
    await (delete(
      textCorrectionPoints,
    )..where((t) => t.bookId.equals(bookId))).go();
    await dropHeardPoints(bookId);
    await dropSummaries(bookId);
    await dropAudioTextMaps(bookId);
    await (delete(
      settings,
    )..where((t) => t.key.equals('companion.readingFree.$bookId'))).go();
    // The details of the matches (see `match_store.dart`).
    await (delete(
      settings,
    )..where((t) => t.key.equals('companion.matches.$bookId'))).go();
    await clearPreservedMarker(bookId);
  }

  /// Removes everything preserved for the text [textId], for every
  /// audiobook (its file is going away).
  Future<void> dropPreservedOfText(String textId) async {
    final markers =
        await (select(settings)..where(
              (t) =>
                  t.key.like('$preservedMarkerPrefix%') &
                  t.value.equals(textId),
            ))
            .get();
    for (final marker in markers) {
      await dropBookDerivedData(
        marker.key.substring(preservedMarkerPrefix.length),
      );
    }
  }
}
