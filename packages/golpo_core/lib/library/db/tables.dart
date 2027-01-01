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

/// A companion text (EPUB, MOBI or TXT) stored by Golpo (schema v5,
/// add-companion-texts D1). [bookId] is the audiobook it is linked to; null
/// means an unlinked text that keeps its own lifetime. At most one text per
/// book: [bookId] is unique (SQLite allows many NULLs). Deleting the book
/// unlinks the text instead of deleting the row, so the file can be kept
/// (design D12; "also delete its text" is an explicit service operation).
@DataClassName('CompanionTextRow')
class CompanionTexts extends Table {
  /// UUID; names the text's directory under the storage root.
  TextColumn get id => text()();

  /// The linked audiobook; null for an unlinked text.
  TextColumn get bookId => text().nullable().unique().references(
    Items,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// `epub`, `mobi` or `txt`.
  TextColumn get format => text().check(
    const CustomExpression<bool>("\"format\" IN ('epub', 'mobi', 'txt')"),
  )();

  /// Display title.
  TextColumn get title => text()();

  /// Authors, display text.
  TextColumn get authors => text().withDefault(const Constant(''))();

  /// BCP 47 language tag; null when unknown.
  TextColumn get language => text().nullable()();

  /// `device` (picked file) or `plugin` (downloaded through a plugin).
  TextColumn get sourceKind => text().check(
    const CustomExpression<bool>("\"source_kind\" IN ('device', 'plugin')"),
  )();

  /// The plugin that supplied the text; null for `device`.
  TextColumn get pluginId => text().nullable()();

  /// The text's id at the plugin; null for `device`.
  TextColumn get pluginItemId => text().nullable()();

  /// Size of the stored original in bytes.
  IntColumn get size =>
      integer().check(const CustomExpression<bool>('"size" >= 0'))();

  /// SHA-256 of the stored original, lower-case hex.
  TextColumn get sha256 => text()();

  /// Version of the converter that wrote the cache; a bump rebuilds it.
  IntColumn get convertedVersion => integer()();

  /// Per-book opt-in to a whole-book proportional estimate for a one-file
  /// audiobook without chapters (design D16).
  BoolColumn get wholeBookEstimate =>
      boolean().withDefault(const Constant(false))();

  /// When the text entered Golpo.
  DateTimeColumn get importedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Which text chapter plays with which audio chapter (design D1, D8).
/// Rows go with the book.
@DataClassName('TextChapterMatchRow')
class TextChapterMatches extends Table {
  /// The audiobook.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Zero-based audio chapter index.
  IntColumn get audioChapterIndex => integer().check(
    const CustomExpression<bool>('"audio_chapter_index" >= 0'),
  )();

  /// Zero-based text chapter index; null when the chapter has no text.
  IntColumn get textChapterIndex => integer().nullable().check(
    const CustomExpression<bool>(
      '"text_chapter_index" IS NULL OR "text_chapter_index" >= 0',
    ),
  )();

  /// `auto` (matcher) or `manual` (the user's choice).
  TextColumn get origin => text().check(
    const CustomExpression<bool>("\"origin\" IN ('auto', 'manual')"),
  )();

  /// Match confidence from 0 to 1.
  RealColumn get confidence => real().check(
    const CustomExpression<bool>('"confidence" BETWEEN 0 AND 1'),
  )();

  @override
  Set<Column<Object>> get primaryKey => {bookId, audioChapterIndex};
}

/// Where the user stopped reading, one row per book. Rows go with the book.
@DataClassName('TextReadingPositionRow')
class TextReadingPositions extends Table {
  /// The audiobook.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Zero-based text chapter.
  IntColumn get textChapter =>
      integer().check(const CustomExpression<bool>('"text_chapter" >= 0'))();

  /// Zero-based block within the chapter.
  IntColumn get blockIndex =>
      integer().check(const CustomExpression<bool>('"block_index" >= 0'))();

  /// Character offset within the block.
  IntColumn get charOffset => integer()
      .withDefault(const Constant(0))
      .check(const CustomExpression<bool>('"char_offset" >= 0'))();

  /// When the position was saved.
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// User corrections of the estimated in-chapter position (design D16). One
/// row ties an audio time inside a chapter to a word of the text. Rows go
/// with the book. [audioChapterId] is plain text (the chapter's id), not a
/// reference, because chapter rows are rebuilt when a book is rescanned.
@DataClassName('TextCorrectionPointRow')
@TableIndex(
  name: 'text_correction_points_chapter',
  columns: {#bookId, #audioChapterId},
)
class TextCorrectionPoints extends Table {
  /// The audiobook.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The audio chapter's id.
  TextColumn get audioChapterId => text()();

  /// Audio position inside the chapter, in milliseconds.
  IntColumn get audioMs =>
      integer().check(const CustomExpression<bool>('"audio_ms" >= 0'))();

  /// Zero-based text block holding the word.
  IntColumn get textBlock =>
      integer().check(const CustomExpression<bool>('"text_block" >= 0'))();

  /// Word offset inside the chapter.
  IntColumn get wordOffset =>
      integer().check(const CustomExpression<bool>('"word_offset" >= 0'))();

  /// When the correction was made.
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {bookId, audioChapterId, audioMs};
}

/// Places in the text that listening found (locate-by-listening design D7).
/// Same columns as [TextCorrectionPoints], in a table of their own so that
/// the user's points stay untouched. Rows go with the book. Device-local:
/// never part of a backup.
@DataClassName('TextHeardPointRow')
class TextHeardPoints extends Table {
  /// The audiobook.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The audio chapter's id, as in [TextCorrectionPoints].
  TextColumn get audioChapterId => text()();

  /// Audio position inside the chapter, in milliseconds.
  IntColumn get audioMs =>
      integer().check(const CustomExpression<bool>('"audio_ms" >= 0'))();

  /// Zero-based text block holding the word.
  IntColumn get textBlock =>
      integer().check(const CustomExpression<bool>('"text_block" >= 0'))();

  /// Word offset inside the chapter.
  IntColumn get wordOffset =>
      integer().check(const CustomExpression<bool>('"word_offset" >= 0'))();

  /// When the place was found.
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {bookId, audioChapterId, audioMs};
}

/// Recent searches (add-search-and-downloads design D4): the query text and
/// when it was last run, nothing else. Device-local: never part of a backup
/// (the backup exporter writes only its registered sections).
@DataClassName('RecentSearchRow')
@TableIndex(name: 'recent_searches_last_used', columns: {#lastUsed})
class RecentSearches extends Table {
  /// The normalised query, lower-cased: the dedupe key.
  TextColumn get foldKey => text()();

  /// The query as the user last typed it, after normalisation.
  TextColumn get query => text()();

  /// When it was last run, in microseconds since the epoch (UTC). Strictly
  /// increasing across rows so the order is never a tie.
  IntColumn get lastUsed => integer()();

  @override
  Set<Column<Object>> get primaryKey => {foldKey};
}

/// The play queue (add-playback task 3.15), kept across restarts on the
/// device and in no backup (the exporter writes only its registered sections).
/// One row per queued book; [position] is the 0-based order, head first, and
/// is unique so the order is never ambiguous.
@DataClassName('PlayQueueRow')
class PlayQueueEntries extends Table {
  @override
  String get tableName => 'play_queue';

  /// The queued book; deleting the book removes the row.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The place in the queue, from 0 (the head).
  IntColumn get position => integer().unique()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// What a download entry brings in (add-search-and-downloads design D8).
enum DownloadKind {
  /// An audiobook; handed to the library at completion.
  audiobook,

  /// A companion text for an existing book (add-companion-texts).
  text,
}

/// Where an entry stands in the queue (design D8). The transitions belong to
/// the download manager; the store only keeps the value.
enum DownloadEntryState {
  /// Added, waiting for a slot.
  queued,

  /// Held back by a policy (network, storage); `state_reason` says which.
  waiting,

  /// Transferring or finishing a file.
  active,

  /// Paused by the user; partial data is kept.
  paused,

  /// Stopped until the user acts; `state_reason` and `attention_fix` say why.
  needsAttention,

  /// Handed off to its handler.
  finished,

  /// The plugin is still preparing the files (add-librivox-debrid design
  /// D15): no files yet, nothing to schedule. Stored as text like the other
  /// values; the `state` column has no CHECK on its values, so this needs no
  /// migration. `metadata_json` holds the last kept preparing detail.
  preparing,
}

/// Where one file stands (design D8).
enum DownloadFileState {
  /// Not started.
  pending,

  /// Bytes are moving.
  transferring,

  /// All bytes are on disk, not yet checked.
  downloaded,

  /// Length and SHA-256 are being checked.
  verifying,

  /// Being decrypted.
  decrypting,

  /// Verified (and decrypted) in the staging directory.
  complete,

  /// Failed; `error_code` says why.
  failed,
}

/// The persistent download queue (schema v7, add-search-and-downloads design
/// D8). One row per title. Holds no URL, header, key or token: the manager
/// asks the plugin for a fresh descriptor on resume (design D10) and keys and
/// headers live in secure storage (design D9, D12).
///
/// [bookId] has no foreign key: for an audiobook the library book does not
/// exist until hand-off (design D14). [targetBookId] does, so deleting the
/// book a text was meant for removes the entry (and its files) with it.
@DataClassName('DownloadRow')
@TableIndex(name: 'downloads_queue_order', columns: {#queueOrder})
@TableIndex(name: 'downloads_plugin_item', columns: {#pluginId, #itemId})
class Downloads extends Table {
  /// Entry id (UUID); names the entry's part-file directory.
  TextColumn get id => text()();

  /// `audiobook` or `text`.
  TextColumn get kind => textEnum<DownloadKind>()();

  /// The book id assigned at enqueue; the library keeps it at hand-off so
  /// positions and bookmarks made while downloading survive. Unique.
  TextColumn get bookId => text().unique()();

  /// The existing book a `text` entry is for; null for an `audiobook`.
  TextColumn get targetBookId =>
      text().nullable().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The plugin that supplied the title. Plain text: not a reference.
  TextColumn get pluginId => text()();

  /// The title's id at the plugin.
  TextColumn get itemId => text()();

  /// Display title when enqueued.
  TextColumn get title => text()();

  /// Display author when enqueued.
  TextColumn get author => text().nullable()();

  /// The entry state.
  TextColumn get state => textEnum<DownloadEntryState>()();

  /// Why the entry is waiting or needs attention (a stable code).
  TextColumn get stateReason => text().nullable()();

  /// The fix offered for `needsAttention` (a stable code, for example
  /// `sign-in`).
  TextColumn get attentionFix => text().nullable()();

  /// Position in the queue: first in, first out; one above the highest live
  /// entry at enqueue.
  IntColumn get queueOrder => integer()();

  /// One-time "Download now on cellular" for this entry.
  BoolColumn get cellularOnce => boolean().withDefault(const Constant(false))();

  /// The descriptor's content-key scheme name; the key itself is in secure
  /// storage. Null when the files are not encrypted.
  TextColumn get encryptionScheme => text().nullable()();

  /// JSON the hand-off needs after a restart (chapters, metadata); never a
  /// URL, header or key.
  TextColumn get metadataJson => text().nullable()();

  /// When the entry was enqueued, epoch milliseconds (UTC).
  IntColumn get enqueuedAt => integer()();

  /// When the entry last changed, epoch milliseconds (UTC).
  IntColumn get updatedAt => integer()();

  /// When the entry was handed off; null before.
  IntColumn get finishedAt => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK ("kind" = \'text\' OR "target_book_id" IS NULL)',
  ];
}

/// One file of a download entry (schema v7). Deleted with its entry.
@DataClassName('DownloadFileRow')
class DownloadFiles extends Table {
  /// The owning entry.
  TextColumn get entryId =>
      text().references(Downloads, #id, onDelete: KeyAction.cascade)();

  /// Position among the entry's files, from 0 (play and hand-off order).
  IntColumn get ordinal =>
      integer().check(const CustomExpression<bool>('"ordinal" >= 0'))();

  /// The file state.
  TextColumn get state => textEnum<DownloadFileState>()();

  /// Expected size of the transferred bytes (ciphertext when encrypted).
  IntColumn get sizeBytes =>
      integer().check(const CustomExpression<bool>('"size_bytes" >= 0'))();

  /// Expected SHA-256 of the transferred bytes, lower-case hex; null when the
  /// descriptor has none.
  TextColumn get sha256 => text().nullable()();

  /// The descriptor's MIME type.
  TextColumn get mimeType => text()();

  /// Bytes written to the part file at the last flush. Advisory: the part
  /// file's length on disk is the truth (design D9).
  IntColumn get bytesDone => integer()
      .withDefault(const Constant(0))
      .check(const CustomExpression<bool>('"bytes_done" >= 0'))();

  /// `ETag` of the last response, sent back as `If-Range`.
  TextColumn get etag => text().nullable()();

  /// `Last-Modified` of the last response, the `If-Range` fallback.
  TextColumn get lastModified => text().nullable()();

  /// Transfer or verification attempts so far.
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Stable code of the last failure, without secrets.
  TextColumn get errorCode => text().nullable()();

  /// When the file last changed, epoch milliseconds (UTC).
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {entryId, ordinal};
}

/// What the library knows about a book beyond its row in [Items], one row per
/// detail, with where each came from (schema v10). Deleted with the book.
///
/// `field` is the name of a `MissingDetail`. No row means "not known"; a row
/// of the user without a value means "the user cleared it". `author` and
/// `cover` keep their value in [Items]: their row only remembers which file or
/// plugin gave it, with a copy of the value to tell when it changed since.
@DataClassName('BookDetailRow')
class BookDetailRows extends Table {
  @override
  String get tableName => 'book_details';

  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Which detail.
  TextColumn get field => text()();

  /// The value: text, or JSON for narrators and series; null when cleared.
  TextColumn get value => text().nullable()();

  /// Who the value is from.
  TextColumn get origin => text().check(
    const CustomExpression<bool>("\"origin\" IN ('user', 'file', 'plugin')"),
  )();

  /// The plugin's id for the origin `plugin`, else null.
  TextColumn get pluginId => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {bookId, field};

  @override
  List<String> get customConstraints => [
    'CHECK (("origin" = \'plugin\') = ("plugin_id" IS NOT NULL))',
    'CHECK ("value" IS NOT NULL OR "origin" = \'user\')',
  ];
}

/// The audio of a book that was really played (add-book-summaries design
/// D15), in milliseconds of the book's own timeline. The stretches of one book
/// lie apart: one that touches another is joined to it when it is written, so
/// a book listened to from start to end has one row (schema v11). Written and
/// read through `played_rows.dart` only. Rows go with the book.
@DataClassName('PlayedStretchRow')
class PlayedStretches extends Table {
  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Where playing began.
  IntColumn get startMs =>
      integer().check(const CustomExpression<bool>('"start_ms" >= 0'))();

  /// Where it stopped.
  IntColumn get endMs => integer()();

  @override
  Set<Column<Object>> get primaryKey => {bookId, startMs};

  @override
  List<String> get customConstraints => ['CHECK ("end_ms" > "start_ms")'];
}

/// Whether the listener was asked "Have you heard everything up to here?"
/// about a book begun before Golpo recorded what is played, and the answer
/// (add-book-summaries design D16, schema v11). No row: not asked. After a yes
/// the audio itself is in [PlayedStretches]. Rows go with the book.
@DataClassName('HeardBeforeAnswerRow')
class HeardBeforeAnswers extends Table {
  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The answer.
  BoolColumn get heard => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// Summaries an AI made (add-book-summaries design D8, schema v11). Rows go
/// with the book and with its text, and are never part of a backup: they can
/// be made again. Written and read through `SummaryStore` only.
@DataClassName('BookSummaryRow')
class BookSummaries extends Table {
  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// What was summarised: the name of a `SummaryKind`.
  TextColumn get kind => text().check(
    const CustomExpression<bool>(
      "\"kind\" IN ('chapter', 'storySoFar', 'character', 'place')",
    ),
  )();

  /// Which one: the text chapter's index, the folded name, or empty for the
  /// story so far.
  TextColumn get subject => text()();

  /// The name as the user wrote it, for a character or place.
  TextColumn get name => text().nullable()();

  /// How far it reaches: the audio chapter, ...
  IntColumn get audioChapter =>
      integer().check(const CustomExpression<bool>('"audio_chapter" >= 0'))();

  /// ... the text chapter ...
  IntColumn get textChapter =>
      integer().check(const CustomExpression<bool>('"text_chapter" >= 0'))();

  /// ... and the first block of it that is not covered.
  IntColumn get blockEnd =>
      integer().check(const CustomExpression<bool>('"block_end" >= 0'))();

  /// The model that made it.
  TextColumn get model => text()();

  /// Fingerprint of the text it was made from.
  TextColumn get fingerprint => text()();

  /// The summary.
  TextColumn get body => text()();

  /// When it was made.
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {bookId, kind, subject};
}

/// The people and places a model found in the chapters of a book
/// (add-book-summaries design D20, schema v12), one row for each chapter it
/// was asked about, also when it found none. Rows go with the book and with
/// its text, and are never part of a backup. Written and read through
/// `SummaryStore` only.
@DataClassName('ChapterNamesRow')
class ChapterNameRows extends Table {
  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The text chapter's index.
  IntColumn get textChapter =>
      integer().check(const CustomExpression<bool>('"text_chapter" >= 0'))();

  /// How far the text reached: the audio chapter ...
  IntColumn get audioChapter =>
      integer().check(const CustomExpression<bool>('"audio_chapter" >= 0'))();

  /// ... and the first block of the text chapter that was not part of it.
  IntColumn get blockEnd =>
      integer().check(const CustomExpression<bool>('"block_end" >= 0'))();

  /// The model that was asked.
  TextColumn get model => text()();

  /// Fingerprint of the text and the instruction.
  TextColumn get fingerprint => text()();

  /// The names as JSON.
  TextColumn get body => text()();

  /// When they were found.
  DateTimeColumn get createdAt => dateTime()();

  @override
  String get tableName => 'chapter_names';

  @override
  Set<Column<Object>> get primaryKey => {bookId, textChapter};
}

/// The same people and places joined over the chapters heard, one row for a
/// book (add-book-summaries design D20, schema v12). Everything said about
/// [ChapterNameRows] holds here too.
@DataClassName('JoinedNamesRow')
class JoinedNameRows extends Table {
  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// The model that joined them.
  TextColumn get model => text()();

  /// Fingerprint of the chapters they are from and the instruction.
  TextColumn get fingerprint => text()();

  /// The chapters and the joined names as JSON.
  TextColumn get body => text()();

  /// When they were joined.
  DateTimeColumn get createdAt => dateTime()();

  @override
  String get tableName => 'joined_names';

  @override
  Set<Column<Object>> get primaryKey => {bookId};
}

/// The books whose audio is laid beside their text by listening
/// (follow-the-audio design D4, schema v13): one row from the first work on,
/// gone with the book, with any unlink and with the text. Written and read
/// through `DriftAudioTextMapStore` only, like the two tables below it. Not
/// part of a library backup.
@DataClassName('AudioTextMapBookRow')
class AudioTextMapBooks extends Table {
  /// The book.
  TextColumn get bookId =>
      text().references(Items, #id, onDelete: KeyAction.cascade)();

  /// Its text. Follows when the same text gets its file again under a new id.
  TextColumn get textId => text().references(
    CompanionTexts,
    #id,
    onUpdate: KeyAction.cascade,
    onDelete: KeyAction.cascade,
  )();

  /// Fingerprint of the text the work is for.
  TextColumn get textPrint => text()();

  /// Whether the listener stopped the work.
  BoolColumn get stopped => boolean().withDefault(const Constant(false))();

  /// Why text and audio do not fit: the name of a `MapRefusal`, or null.
  TextColumn get refusal => text().nullable()();

  /// Fingerprint of all audio files the refusal is about.
  TextColumn get refusedAudio => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {bookId};

  @override
  List<String> get customConstraints => [
    'CHECK (("refusal" IS NULL) = ("refused_audio" IS NULL))',
  ];
}

/// The map between one audio file and the text (follow-the-audio design D4,
/// schema v13), or how far the work on it is. Gone with the file's row in
/// [BookParts], so also when the audio of a book is replaced.
@DataClassName('AudioTextMapRow')
class AudioTextMaps extends Table {
  /// The audio file.
  TextColumn get partId =>
      text().references(BookParts, #id, onDelete: KeyAction.cascade)();

  /// Its book.
  TextColumn get bookId => text().references(
    AudioTextMapBooks,
    #bookId,
    onDelete: KeyAction.cascade,
  )();

  /// Fingerprint of the audio file.
  TextColumn get audioPrint => text()();

  /// Whether all of the file was listened to and [body] is final. The words
  /// heard are gone then.
  BoolColumn get done => boolean().withDefault(const Constant(false))();

  /// How often the work began since it last ended in order.
  IntColumn get starts => integer()
      .withDefault(const Constant(0))
      .check(const CustomExpression<bool>('"starts" >= 0'))();

  /// Whether the file is left out because it brought the app down.
  BoolColumn get leftOut => boolean().withDefault(const Constant(false))();

  /// The `audioTextMapVersion` of [body]; null without one.
  IntColumn get version => integer().nullable()();

  /// The map, as `encodeAudioTextMap` writes it: times and numbers of words,
  /// never words.
  BlobColumn get body => blob().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {partId};

  @override
  List<String> get customConstraints => [
    'CHECK (("version" IS NULL) = ("body" IS NULL))',
    'CHECK ("done" = 0 OR "body" IS NOT NULL)',
  ];
}

/// The words heard so far in an audio file whose map is not done
/// (follow-the-audio design D4, schema v13), one row for each piece listened
/// to, so that keeping a minute of work writes that minute only. Content of
/// the book: never logged and never in a library backup, and deleted when the
/// map is done.
@DataClassName('HeardPieceRow')
class HeardPieceRows extends Table {
  @override
  String get tableName => 'heard_pieces';

  /// The audio file.
  TextColumn get partId =>
      text().references(AudioTextMaps, #partId, onDelete: KeyAction.cascade)();

  /// Where the piece starts in the file.
  IntColumn get fromMs =>
      integer().check(const CustomExpression<bool>('"from_ms" >= 0'))();

  /// Where it ends.
  IntColumn get toMs => integer()();

  /// The words with their times, as `encodeHeardPiece` writes them.
  BlobColumn get body => blob()();

  @override
  Set<Column<Object>> get primaryKey => {partId, fromMs};

  @override
  List<String> get customConstraints => ['CHECK ("to_ms" > "from_ms")'];
}
