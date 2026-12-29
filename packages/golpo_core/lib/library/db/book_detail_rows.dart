/// The one place that reads and writes the rows of `book_details`. Everything
/// here joins the caller's transaction.
library;

import 'package:drift/drift.dart';
import 'package:sqlite3/common.dart' show SqliteException;

import '../book_metadata.dart';
import '../library_repository.dart';
import 'library_database.dart';

/// A row of `book_details`; [text] is null when the user cleared the field.
final class StoredBookDetail {
  const StoredBookDetail(this.field, this.text, this.source);

  final MissingDetail field;

  /// The value as `encodeDetail` writes it.
  final String? text;
  final DetailSource source;
}

/// The stored details of [bookId] by field. Rows this version cannot read (a
/// field of a newer one) are left out.
Future<Map<MissingDetail, StoredBookDetail>> readBookDetailRows(
  LibraryDatabase db,
  String bookId,
) async {
  final rows = await (db.select(
    db.bookDetailRows,
  )..where((t) => t.bookId.equals(bookId))).get();
  final fields = MissingDetail.values.asNameMap();
  return {
    for (final r in rows)
      if (fields[r.field] case final field?)
        if (detailSourceOf(r.origin, r.pluginId) case final source?)
          field: StoredBookDetail(field, r.value, source),
  };
}

/// The source named by [origin] and [pluginId], or null when they name none.
DetailSource? detailSourceOf(Object? origin, Object? pluginId) =>
    switch ((origin, pluginId)) {
      ('user', _) => const DetailSource.user(),
      ('file', _) => const DetailSource.file(),
      ('plugin', final String id) when id.isNotEmpty => DetailSource.plugin(id),
      _ => null,
    };

/// Writes [detail] of [bookId] over the row that is there.
///
/// The text of a failed statement holds its values, and callers log and show
/// errors: a failure is thrown on without them, as a [LibraryException].
Future<void> writeBookDetailRow(
  LibraryDatabase db,
  String bookId,
  StoredBookDetail detail,
) async {
  try {
    await db
        .into(db.bookDetailRows)
        .insertOnConflictUpdate(
          BookDetailRowsCompanion.insert(
            bookId: bookId,
            field: detail.field.name,
            value: Value(detail.text),
            origin: detail.source.origin.name,
            pluginId: Value(detail.source.pluginId),
          ),
        );
  } on Object catch (e, stack) {
    final code = e is SqliteException ? ' ${e.extendedResultCode}' : '';
    Error.throwWithStackTrace(
      LibraryException(
        LibraryErrorKind.writeFailed,
        'Storing the ${detail.field.name} of book $bookId failed '
        '(${e.runtimeType}$code).',
      ),
      stack,
    );
  }
}

/// Removes the row of [field].
Future<void> deleteBookDetailRow(
  LibraryDatabase db,
  String bookId,
  MissingDetail field,
) => (db.delete(
  db.bookDetailRows,
)..where((t) => t.bookId.equals(bookId) & t.field.equals(field.name))).go();
