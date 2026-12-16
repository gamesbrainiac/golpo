/// Immutable domain models for the library tree.
///
/// Named `Library*`, `BookFile` and `BookChapter` so they do not collide with
/// the Drift row classes (`Item`, `BookPart`, `Chapter`) that the database
/// layer exports.
library;

/// A node in the library tree: a book or a folder.
sealed class LibraryItem {
  const LibraryItem({
    required this.id,
    required this.parentId,
    required this.sortOrder,
    required this.title,
    required this.addedAt,
  });

  /// UUID, stable for the life of the item (survives rename and move).
  final String id;

  /// Containing folder; null at the library root.
  final String? parentId;

  /// Dense zero-based position among siblings.
  final int sortOrder;

  /// Display title.
  final String title;

  /// When the item entered the library.
  final DateTime addedAt;
}

/// A folder holding books and other folders.
final class LibraryFolder extends LibraryItem {
  const LibraryFolder({
    required super.id,
    required super.parentId,
    required super.sortOrder,
    required super.title,
    required super.addedAt,
  });

  @override
  bool operator ==(Object other) =>
      other is LibraryFolder &&
      other.id == id &&
      other.parentId == parentId &&
      other.sortOrder == sortOrder &&
      other.title == title &&
      other.addedAt == addedAt;

  @override
  int get hashCode => Object.hash(id, parentId, sortOrder, title, addedAt);

  @override
  String toString() => 'LibraryFolder($id, "$title", order $sortOrder)';
}

/// A listenable audiobook (files and chapters come with [BookDetails]).
final class LibraryBook extends LibraryItem {
  const LibraryBook({
    required super.id,
    required super.parentId,
    required super.sortOrder,
    required super.title,
    required super.addedAt,
    this.author,
    this.coverPath,
    this.sourceId,
    this.sourceUrl,
    this.contentHash,
    this.isLinked = false,
  });

  /// Author, if known.
  final String? author;

  /// Cover image path relative to the storage root.
  final String? coverPath;

  /// Plugin or import source label.
  final String? sourceId;

  /// Where the book was downloaded from, if it was.
  final String? sourceUrl;

  /// Content hash used for duplicate detection.
  final String? contentHash;

  /// Whether any part of the book is linked to a file outside Golpo's
  /// storage instead of copied into it.
  final bool isLinked;

  @override
  bool operator ==(Object other) =>
      other is LibraryBook &&
      other.id == id &&
      other.parentId == parentId &&
      other.sortOrder == sortOrder &&
      other.title == title &&
      other.addedAt == addedAt &&
      other.author == author &&
      other.coverPath == coverPath &&
      other.sourceId == sourceId &&
      other.sourceUrl == sourceUrl &&
      other.contentHash == contentHash &&
      other.isLinked == isLinked;

  @override
  int get hashCode => Object.hash(
    id,
    parentId,
    sortOrder,
    title,
    addedAt,
    author,
    coverPath,
    sourceId,
    sourceUrl,
    contentHash,
    isLinked,
  );

  @override
  String toString() => 'LibraryBook($id, "$title", order $sortOrder)';
}

/// Where a linked file lives: a document in the user's own storage, read in
/// place under a persisted grant (add-library design L4).
final class LinkedLocation {
  const LinkedLocation({
    required this.documentUri,
    required this.grantUri,
    required this.displayName,
    required this.modifiedAt,
  });

  /// Document reference (Android document URI).
  final String documentUri;

  /// The persisted grant that covers [documentUri].
  final String grantUri;

  /// File name shown to the user.
  final String displayName;

  /// Last-modified time of the document when it was linked.
  final DateTime modifiedAt;

  @override
  bool operator ==(Object other) =>
      other is LinkedLocation &&
      other.documentUri == documentUri &&
      other.grantUri == grantUri &&
      other.displayName == displayName &&
      other.modifiedAt == modifiedAt;

  @override
  int get hashCode =>
      Object.hash(documentUri, grantUri, displayName, modifiedAt);

  @override
  String toString() => 'LinkedLocation($displayName)';
}

/// One audio file of a book.
final class BookFile {
  const BookFile({
    required this.id,
    required this.index,
    required this.relativePath,
    required this.durationMs,
    required this.sizeBytes,
    this.link,
  });

  /// UUID.
  final String id;

  /// Zero-based play order.
  final int index;

  /// Path relative to the book's directory.
  final String relativePath;

  /// Duration in milliseconds.
  final int durationMs;

  /// Size in bytes.
  final int sizeBytes;

  /// The linked document, or null when the file is a copy in Golpo's
  /// storage. For a linked file [relativePath] is its display path inside
  /// the link.
  final LinkedLocation? link;

  @override
  bool operator ==(Object other) =>
      other is BookFile &&
      other.id == id &&
      other.index == index &&
      other.relativePath == relativePath &&
      other.durationMs == durationMs &&
      other.sizeBytes == sizeBytes &&
      other.link == link;

  @override
  int get hashCode =>
      Object.hash(id, index, relativePath, durationMs, sizeBytes, link);
}

/// A chapter on the book's own timeline.
final class BookChapter {
  const BookChapter({
    required this.id,
    required this.index,
    required this.title,
    required this.startMs,
    required this.endMs,
  });

  /// UUID.
  final String id;

  /// Zero-based order.
  final int index;

  /// Chapter title.
  final String title;

  /// Start offset in milliseconds from the start of the book.
  final int startMs;

  /// End offset in milliseconds from the start of the book.
  final int endMs;

  @override
  bool operator ==(Object other) =>
      other is BookChapter &&
      other.id == id &&
      other.index == index &&
      other.title == title &&
      other.startMs == startMs &&
      other.endMs == endMs;

  @override
  int get hashCode => Object.hash(id, index, title, startMs, endMs);
}

/// A book with its files and chapters, both in play order.
final class BookDetails {
  const BookDetails({
    required this.book,
    required this.files,
    required this.chapters,
  });

  /// The book row.
  final LibraryBook book;

  /// Audio files in play order.
  final List<BookFile> files;

  /// Chapters in order.
  final List<BookChapter> chapters;
}

/// An audio file to store with a new book. Its position is its list index.
final class NewBookFile {
  const NewBookFile({
    required this.relativePath,
    this.durationMs = 0,
    this.sizeBytes = 0,
    this.link,
  });

  /// Path relative to the book's directory (for a linked file, its display
  /// path inside the link).
  final String relativePath;

  /// Duration in milliseconds.
  final int durationMs;

  /// Size in bytes.
  final int sizeBytes;

  /// The linked document, or null for a file copied into Golpo's storage.
  final LinkedLocation? link;
}

/// A chapter to store with a new book. Its position is its list index.
final class NewBookChapter {
  const NewBookChapter({
    required this.title,
    required this.startMs,
    required this.endMs,
  });

  /// Chapter title.
  final String title;

  /// Start offset in milliseconds from the start of the book.
  final int startMs;

  /// End offset in milliseconds from the start of the book.
  final int endMs;
}

/// Everything needed to create a book in one transaction.
final class NewBook {
  const NewBook({
    required this.title,
    this.id,
    this.parentId,
    this.author,
    this.coverPath,
    this.sourceId,
    this.sourceUrl,
    this.contentHash,
    this.files = const [],
    this.chapters = const [],
  });

  /// Pre-assigned UUID (the download manager assigns it at enqueue). When
  /// null the repository generates one.
  final String? id;

  /// Display title.
  final String title;

  /// Destination folder; null for the library root.
  final String? parentId;

  /// Author, if known.
  final String? author;

  /// Cover image path relative to the storage root.
  final String? coverPath;

  /// Plugin or import source label.
  final String? sourceId;

  /// Where the book was downloaded from, if it was.
  final String? sourceUrl;

  /// Content hash used for duplicate detection.
  final String? contentHash;

  /// Audio files in play order.
  final List<NewBookFile> files;

  /// Chapters in order.
  final List<NewBookChapter> chapters;
}
