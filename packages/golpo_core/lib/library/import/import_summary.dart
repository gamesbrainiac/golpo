/// The result of a batch import, ready for the summary dialog and for a
/// screen-reader announcement.
library;

import 'import_rejection.dart';

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A book that is now in the library.
final class ImportedBookEntry {
  const ImportedBookEntry({
    required this.bookId,
    required this.title,
    required this.requestIndex,
  });

  final String bookId;
  final String title;

  /// Position of the book in the selection.
  final int requestIndex;

  @override
  bool operator ==(Object other) =>
      other is ImportedBookEntry &&
      other.bookId == bookId &&
      other.title == title &&
      other.requestIndex == requestIndex;

  @override
  int get hashCode => Object.hash(bookId, title, requestIndex);

  @override
  String toString() => 'ImportedBookEntry($bookId, $title)';
}

/// A file that was rejected, with the reason. Only the file name is kept,
/// never the full path.
final class RejectedFile {
  const RejectedFile({
    required this.fileName,
    required this.reason,
    required this.requestIndex,
  });

  final String fileName;
  final RejectionReason reason;

  /// Position of the book the file belonged to in the selection. When one
  /// part of a multi-file book is rejected the whole book is, and only the
  /// failing parts are listed.
  final int requestIndex;

  /// "name: reason", for lists.
  String get description => '$fileName: ${reason.label}';

  @override
  bool operator ==(Object other) =>
      other is RejectedFile &&
      other.fileName == fileName &&
      other.reason == reason &&
      other.requestIndex == requestIndex;

  @override
  int get hashCode => Object.hash(fileName, reason, requestIndex);

  @override
  String toString() => 'RejectedFile($description)';
}

/// An item left out on purpose, such as a duplicate the user skipped
/// (task 2.6 fills this list).
final class SkippedItem {
  const SkippedItem({
    required this.fileName,
    required this.reason,
    required this.requestIndex,
  });

  final String fileName;
  final String reason;
  final int requestIndex;

  @override
  bool operator ==(Object other) =>
      other is SkippedItem &&
      other.fileName == fileName &&
      other.reason == reason &&
      other.requestIndex == requestIndex;

  @override
  int get hashCode => Object.hash(fileName, reason, requestIndex);

  @override
  String toString() => 'SkippedItem($fileName: $reason)';
}

/// What a batch import did. Lists keep selection order.
final class ImportSummary {
  ImportSummary({
    List<ImportedBookEntry> imported = const [],
    List<RejectedFile> rejected = const [],
    List<SkippedItem> skipped = const [],
    List<String> notAttempted = const [],
    this.cancelled = false,
  }) : imported = List.unmodifiable(imported),
       rejected = List.unmodifiable(rejected),
       skipped = List.unmodifiable(skipped),
       notAttempted = List.unmodifiable(notAttempted);

  /// Books added.
  final List<ImportedBookEntry> imported;

  /// Files that could not be imported.
  final List<RejectedFile> rejected;

  /// Items skipped on purpose (duplicates).
  final List<SkippedItem> skipped;

  /// File names of the books the cancel stopped (including the one that was
  /// running), in selection order.
  final List<String> notAttempted;

  /// Whether the user cancelled the batch.
  final bool cancelled;

  /// Whether something went wrong that the user should look at.
  bool get hasProblems => rejected.isNotEmpty || notAttempted.isNotEmpty;

  /// One sentence for the dialog title and the screen reader, such as
  /// "3 books imported, 2 files could not be imported".
  String get announcement {
    String files(int count) => '$count ${count == 1 ? 'file' : 'files'}';
    final parts = <String>[
      '${imported.length} ${imported.length == 1 ? 'book' : 'books'} imported',
      if (rejected.isNotEmpty)
        '${files(rejected.length)} could not be imported',
      if (skipped.isNotEmpty)
        '${skipped.length} '
            '${skipped.length == 1 ? 'duplicate' : 'duplicates'} skipped',
      if (notAttempted.isNotEmpty)
        '${files(notAttempted.length)} not imported because the import was '
            'cancelled',
    ];
    return parts.join(', ');
  }

  @override
  bool operator ==(Object other) =>
      other is ImportSummary &&
      other.cancelled == cancelled &&
      _listEq(other.imported, imported) &&
      _listEq(other.rejected, rejected) &&
      _listEq(other.skipped, skipped) &&
      _listEq(other.notAttempted, notAttempted);

  @override
  int get hashCode => Object.hash(
    cancelled,
    Object.hashAll(imported),
    Object.hashAll(rejected),
    Object.hashAll(skipped),
    Object.hashAll(notAttempted),
  );

  @override
  String toString() => 'ImportSummary($announcement)';
}
