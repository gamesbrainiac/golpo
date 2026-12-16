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

/// A book that is now in the library (added, kept next to its duplicate, or
/// replaced in place).
final class ImportedBookEntry {
  const ImportedBookEntry({
    required this.bookId,
    required this.title,
    required this.requestIndex,
    this.duplicateOfTitle,
    this.copiedFileNames = const [],
  });

  /// Picked documents that were copied into Golpo's storage because they
  /// are not stored on this device and cannot be read in place; the summary
  /// says so with [copiedNote].
  final List<String> copiedFileNames;

  /// The note for a document in [copiedFileNames].
  static String copiedNote(String fileName) =>
      '"$fileName" was copied because it is not stored on this device';

  final String bookId;
  final String title;

  /// For a book kept next to its duplicate ("keep both"): the title of the
  /// existing book it duplicates. Null otherwise.
  final String? duplicateOfTitle;

  /// Position of the book in the selection.
  final int requestIndex;

  @override
  bool operator ==(Object other) =>
      other is ImportedBookEntry &&
      other.bookId == bookId &&
      other.title == title &&
      other.duplicateOfTitle == duplicateOfTitle &&
      _listEq(other.copiedFileNames, copiedFileNames) &&
      other.requestIndex == requestIndex;

  @override
  int get hashCode => Object.hash(
    bookId,
    title,
    requestIndex,
    duplicateOfTitle,
    Object.hashAll(copiedFileNames),
  );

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

/// An item left out on purpose, such as a duplicate the user skipped.
final class SkippedItem {
  const SkippedItem({
    required this.fileName,
    required this.reason,
    required this.requestIndex,
    this.existingTitle,
  });

  final String fileName;
  final String reason;
  final int requestIndex;

  /// For a skipped duplicate: the title of the book already in the library.
  final String? existingTitle;

  @override
  bool operator ==(Object other) =>
      other is SkippedItem &&
      other.fileName == fileName &&
      other.reason == reason &&
      other.existingTitle == existingTitle &&
      other.requestIndex == requestIndex;

  @override
  int get hashCode =>
      Object.hash(fileName, reason, requestIndex, existingTitle);

  @override
  String toString() => 'SkippedItem($fileName: $reason)';
}

/// What a batch import did. Lists keep selection order.
final class ImportSummary {
  ImportSummary({
    List<ImportedBookEntry> imported = const [],
    List<ImportedBookEntry> replaced = const [],
    List<RejectedFile> rejected = const [],
    List<SkippedItem> skipped = const [],
    List<String> notAttempted = const [],
    this.cancelled = false,
  }) : imported = List.unmodifiable(imported),
       replaced = List.unmodifiable(replaced),
       rejected = List.unmodifiable(rejected),
       skipped = List.unmodifiable(skipped),
       notAttempted = List.unmodifiable(notAttempted);

  /// Books added.
  final List<ImportedBookEntry> imported;

  /// Existing books whose content was replaced by a duplicate the user chose
  /// to replace; they keep their id, progress and place. Not counted in
  /// [imported].
  final List<ImportedBookEntry> replaced;

  /// Books in [imported] that were kept next to their duplicate.
  List<ImportedBookEntry> get keptBoth => [
    for (final b in imported)
      if (b.duplicateOfTitle != null) b,
  ];

  /// One note per picked document that was copied because it is not stored
  /// on this device, in selection order.
  List<String> get copiedNotes => [
    for (final b in [...imported, ...replaced])
      for (final n in b.copiedFileNames) ImportedBookEntry.copiedNote(n),
  ];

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
      if (replaced.isNotEmpty)
        '${replaced.length} ${replaced.length == 1 ? 'book' : 'books'} '
            'replaced',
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
      _listEq(other.replaced, replaced) &&
      _listEq(other.rejected, rejected) &&
      _listEq(other.skipped, skipped) &&
      _listEq(other.notAttempted, notAttempted);

  @override
  int get hashCode => Object.hash(
    cancelled,
    Object.hashAll(imported),
    Object.hashAll(replaced),
    Object.hashAll(rejected),
    Object.hashAll(skipped),
    Object.hashAll(notAttempted),
  );

  @override
  String toString() => 'ImportSummary($announcement)';
}
