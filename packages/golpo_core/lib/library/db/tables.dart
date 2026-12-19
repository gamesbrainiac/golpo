import 'package:drift/drift.dart';

/// Kinds of node in the library tree.
enum ItemKind {
  /// A listenable audiobook.
  book,

  /// A container for books and other folders.
  folder,
}

/// Books and folders in one tree. Ids are UUID text, never row numbers.
@TableIndex(name: 'items_parent_order', columns: {#parentId, #sortOrder})
@TableIndex(name: 'items_title_normalized', columns: {#titleNormalized})
@TableIndex(name: 'items_content_hash', columns: {#contentHash})
@TableIndex(name: 'items_added_at', columns: {#addedAt})
class Items extends Table {
  /// UUID.
  TextColumn get id => text()();

  /// Book or folder.
  TextColumn get kind => textEnum<ItemKind>()();

  /// Containing folder; null at the library root. Deleting a folder removes
  /// everything inside it.
  TextColumn get parentId =>
      text().nullable().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Position among siblings (manual order).
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// Display title.
  TextColumn get title => text()();

  /// Lower-cased, diacritic-free title used for search and sorting.
  TextColumn get titleNormalized => text().withDefault(const Constant(''))();

  /// Author, books only.
  TextColumn get author => text().nullable()();

  /// Cover image path relative to the storage root.
  TextColumn get coverPath => text().nullable()();

  /// Plugin or import source label.
  TextColumn get sourceId => text().nullable()();

  /// Where the book was downloaded from, if it was.
  TextColumn get sourceUrl => text().nullable()();

  /// Content hash used for duplicate detection and backup restore.
  TextColumn get contentHash => text().nullable()();

  /// When the item entered the library.
  DateTimeColumn get addedAt => dateTime()();

  /// Lower-cased, diacritic-free author used for search (schema v3); empty
  /// for folders and books without an author.
  TextColumn get authorNormalized => text().withDefault(const Constant(''))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Audio files of a book, in play order. Paths are relative to the book's
/// storage directory, never absolute.
@TableIndex(name: 'book_parts_book_order', columns: {#bookId, #partIndex})
class BookParts extends Table {
  /// UUID.
  TextColumn get id => text()();

  /// Owning book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Zero-based order within the book.
  IntColumn get partIndex => integer()();

  /// File path relative to the book's directory.
  TextColumn get relativePath => text()();

  /// Duration in milliseconds.
  IntColumn get durationMs => integer().withDefault(const Constant(0))();

  /// Size in bytes.
  IntColumn get sizeBytes => integer().withDefault(const Constant(0))();

  /// Document reference of a linked file (Android document URI); null for a
  /// part copied into Golpo's storage. Non-null means the part is linked and
  /// [relativePath] is its display path inside the link.
  TextColumn get documentUri => text().nullable()();

  /// The persisted grant that covers [documentUri]: the document itself for
  /// a picked file, the tree for a folder.
  TextColumn get grantUri => text().nullable()();

  /// File name shown for a linked part.
  TextColumn get displayName => text().nullable()();

  /// Last-modified time of the linked document, epoch milliseconds.
  IntColumn get modifiedAtMs => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {bookId, partIndex},
  ];
}

/// Persisted access grants Golpo holds for linked files and folders.
class LinkedGrants extends Table {
  /// The grant's URI.
  TextColumn get uri => text()();

  /// `document` for a single picked file, `tree` for a picked folder.
  TextColumn get kind => text().check(
    const CustomExpression<bool>("\"kind\" IN ('document', 'tree')"),
  )();

  /// When the grant was taken, epoch milliseconds.
  IntColumn get takenAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {uri};
}

/// Chapters of a book on the book's own timeline.
@TableIndex(name: 'chapters_book_order', columns: {#bookId, #chapterIndex})
class Chapters extends Table {
  /// UUID.
  TextColumn get id => text()();

  /// Owning book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Zero-based order within the book.
  IntColumn get chapterIndex => integer()();

  /// Chapter title.
  TextColumn get title => text()();

  /// Start offset in milliseconds from the start of the book.
  IntColumn get startMs => integer()();

  /// End offset in milliseconds from the start of the book.
  IntColumn get endMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {bookId, chapterIndex},
  ];
}

/// Listening state, one row per book.
@TableIndex(name: 'progress_last_played', columns: {#lastPlayedAt})
class Progress extends Table {
  /// The book this row belongs to.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Position in milliseconds from the start of the book.
  IntColumn get positionMs => integer().withDefault(const Constant(0))();

  /// Whether the book is marked finished.
  BoolColumn get finished => boolean().withDefault(const Constant(false))();

  /// Position kept when a book was marked finished, so it can be undone.
  IntColumn get positionBeforeFinishMs => integer().nullable()();

  /// When playback last paused (used by smart rewind).
  DateTimeColumn get lastPauseAt => dateTime().nullable()();

  /// Per-book playback speed; null means use the global speed.
  RealColumn get speed => real().nullable()();

  /// When the book was last played; null if never.
  DateTimeColumn get lastPlayedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// Key/value settings. Values are opaque text so unknown keys survive.
class Settings extends Table {
  /// Setting key.
  TextColumn get key => text()();

  /// Setting value, usually JSON.
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// How an acquisition attempt ended (stored by name).
enum AcquisitionOutcome {
  /// Started, or waiting for the store to grant the title; not final.
  pending,

  /// Acquired and verified.
  completed,

  /// Cleanly refused by the store.
  failed,

  /// The user cancelled the confirmation.
  cancelled,

  /// A confirmed `acquire` ended without a clear answer.
  unknown,

  /// `acquire` answered but entitlement could not be verified.
  unverified,
}

/// The audit record of acquisition attempts (schema v4, add-search-and-
/// downloads). No foreign key to any plugin table or to `items`: the history
/// outlives plugin removal and book deletion. No column for tokens,
/// credentials, cookies, headers, responses or URLs.
@DataClassName('AcquisitionAttemptRow')
@TableIndex(name: 'acquisition_attempts_started', columns: {#startedAt})
@TableIndex(
  name: 'acquisition_attempts_plugin_started',
  columns: {#pluginId, #startedAt},
)
class AcquisitionAttempts extends Table {
  /// Attempt id (generated by the audit store).
  TextColumn get id => text()();

  /// The plugin's id. Plain text: not a reference.
  TextColumn get pluginId => text()();

  /// The plugin's display name when the attempt started, so the history
  /// reads well after the plugin is removed.
  TextColumn get pluginName => text()();

  /// The book's id at the source.
  TextColumn get sourceId => text()();

  /// The book's title when the attempt started.
  TextColumn get title => text()();

  /// Acquisition method (`credit`).
  TextColumn get method => text()();

  /// Cost shown in the confirmation, in credits.
  IntColumn get creditCost => integer()();

  /// How the user confirmed; always `sheet`.
  TextColumn get confirmationKind => text()
      .withDefault(const Constant('sheet'))
      .check(const CustomExpression<bool>("\"confirmation_kind\" = 'sheet'"))();

  /// How the attempt ended.
  TextColumn get outcome => textEnum<AcquisitionOutcome>()();

  /// Error code of a failed or uncertain attempt.
  TextColumn get errorCode => text().nullable()();

  /// Short sanitised message of a failed or uncertain attempt.
  TextColumn get errorMessage => text().nullable()();

  /// When the attempt started, epoch milliseconds (UTC).
  IntColumn get startedAt => integer()();

  /// When the outcome was recorded, epoch milliseconds; null while pending.
  IntColumn get finishedAt => integer().nullable()();

  /// The library book a completed attempt created. Plain text: the record
  /// outlives the book.
  TextColumn get libraryBookId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
