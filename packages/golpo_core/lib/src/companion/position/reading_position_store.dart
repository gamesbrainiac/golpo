import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../../../playback/clock.dart';
import '../model/text_model.dart';
import '../model/text_position.dart';

/// The settings key that says the reading position of [bookId] was saved
/// while the reader was not following the audio (add-companion-texts task
/// 3.11, no schema change). Present (`1`) means free; absent means following.
String readingSavedFreeKey(String bookId) => 'companion.readingFree.$bookId';

/// Reads and writes where the user stopped reading a book's text, in the
/// `text_reading_positions` row of the book (add-companion-texts D7, task
/// 2.11).
///
/// A position is the chapter, the top-level block and the character offset
/// into the block, never a pixel offset, so a change of font size, spacing or
/// margins restores to the same sentence. The converter version is not
/// stored: after a rebuild with a newer converter [restore] clamps the saved
/// place onto the new document.
///
/// The row belongs to the book's current link: [write] and [read] name the
/// text and do nothing for a text that is not linked to the book (an unlinked
/// or replaced one), so a late save of a closed reader can never create a
/// position for the wrong text. Keeping, relinking, replacing and deleting a
/// text are handled by `CompanionTextService` on the same row.
class ReadingPositionStore {
  /// A store over [database]; [clock] stamps `updated_at`.
  ReadingPositionStore({
    required LibraryDatabase database,
    this._clock = const SystemClock(),
  }) : _db = database;

  final LibraryDatabase _db;
  final Clock _clock;

  Future<bool> _isLinked(String bookId, String textId) async {
    final row =
        await (_db.select(_db.companionTexts)
              ..where((t) => t.id.equals(textId) & t.bookId.equals(bookId)))
            .getSingleOrNull();
    return row != null;
  }

  /// The saved place of [bookId] when [textId] is its linked text, else null.
  /// The place is as stored: see [restore] for one fitted to a document.
  Future<TextLocation?> read(String bookId, String textId) async {
    if (!await _isLinked(bookId, textId)) return null;
    final row = await (_db.select(
      _db.textReadingPositions,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    if (row == null) return null;
    return TextLocation(
      chapterIndex: row.textChapter,
      blockIndex: row.blockIndex,
      charOffset: row.charOffset,
    );
  }

  /// Saves [location] for [bookId]. Returns false, writing nothing, when
  /// [textId] is not the book's linked text.
  Future<bool> write(
    String bookId,
    String textId,
    TextLocation location,
  ) async {
    if (!await _isLinked(bookId, textId)) return false;
    await _db
        .into(_db.textReadingPositions)
        .insertOnConflictUpdate(
          TextReadingPositionsCompanion.insert(
            bookId: bookId,
            textChapter: location.chapterIndex,
            blockIndex: location.blockIndex,
            charOffset: Value(location.charOffset),
            updatedAt: _clock.now(),
          ),
        );
    return true;
  }

  /// Removes the saved place of [bookId] and its saved-while-free mark.
  Future<void> clear(String bookId) async {
    await (_db.delete(
      _db.textReadingPositions,
    )..where((t) => t.bookId.equals(bookId))).go();
    await (_db.delete(
      _db.settings,
    )..where((t) => t.key.equals(readingSavedFreeKey(bookId)))).go();
  }

  /// Whether the saved place of [bookId] was saved while the reader was not
  /// following the audio.
  Future<bool> savedWhileFree(String bookId) async {
    final row =
        await (_db.select(_db.settings)
              ..where((t) => t.key.equals(readingSavedFreeKey(bookId))))
            .getSingleOrNull();
    return row?.value == '1';
  }

  /// Records whether the place saved now was saved while free.
  Future<void> setSavedWhileFree(String bookId, {required bool free}) async {
    if (!free) {
      await (_db.delete(
        _db.settings,
      )..where((t) => t.key.equals(readingSavedFreeKey(bookId)))).go();
      return;
    }
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: readingSavedFreeKey(bookId),
            value: '1',
          ),
        );
  }

  /// The place to open [textId] of [bookId] at: the saved one fitted to
  /// [manifest], or [TextLocation.start] when nothing is saved.
  ///
  /// Fitting: a chapter past the end becomes the start of the last block of
  /// the last chapter; a block past the end of its chapter becomes the start
  /// of the chapter's last block (see [TextLocation.clampedTo]); an offset
  /// past the end of its block, which a converter upgrade can cause, becomes
  /// the block's length. The offset is checked against the block only when
  /// [loadChapter] is given (it loads one chapter of the cache).
  Future<TextLocation> restore(
    String bookId,
    String textId, {
    required TextManifest manifest,
    Future<TextChapter?> Function(int chapterIndex)? loadChapter,
  }) async {
    final saved = await read(bookId, textId);
    if (saved == null) return TextLocation.start;
    final fitted = saved.clampedTo(manifest);
    if (fitted.charOffset == 0 || loadChapter == null) return fitted;
    final chapter = await loadChapter(fitted.chapterIndex);
    return chapter == null ? fitted : fitted.clampedInChapter(chapter);
  }
}
