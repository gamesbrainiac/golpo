/// The companion text service: link, replace, unlink and the unlinked texts
/// query (add-companion-texts task 1.8; design D1 "Data model", D2
/// "Ingestion pipeline", D12 "Backup, deletion and storage"; spec "One
/// companion text per audiobook", "Replacing a link", "Unlinking keeps or
/// deletes the file", "Unlinked texts on this device").
///
/// The service is the caller of [TextIngestPipeline]: its commit callback
/// writes the rows in one transaction after the files are in
/// `Texts/<text id>/`. A failure there removes the files again, so a text
/// never has files without a row. A replace validates the new text fully
/// first (the pipeline) and only then, in the same transaction that inserts
/// the new row, moves the old text to the unlinked texts; a failure or a
/// cancel earlier leaves the old link and its files untouched.
///
/// What is NOT here: chapter matching (group 3 of the change) is a hook,
/// [ChapterMatchRecomputer]; confirmation dialogs are UI (the caller passes
/// `replace: true` once the user confirmed); wiring [start] into the app's
/// start-up is a later task.
library;

import 'dart:async';

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../../../library/db/tables.dart' show ItemKind;
import '../../../library/delete/library_deleter.dart';
import '../../../library/import/import_cancel_token.dart';
import '../../../library/import/import_file_system.dart';
import '../../../library/relative_path.dart';
import '../../../library/storage_root.dart';
import '../../plugins/contracts/text_item.dart' show TextFormat;
import '../ingest/ingest_pipeline.dart';
import '../ingest/ingest_prepare.dart';
import 'link_types.dart';
import 'preserved_book_data.dart';

/// Called after a text was linked to [bookId] (first link, replace or a link
/// of an unlinked text) so the chapter matches can be computed (group 3 of
/// add-companion-texts). A throw is reported as
/// [CompanionLinked.matchHookFailed] and never undoes the link.
///
/// [restored] is false for a fresh link: the book has no matches, reading
/// position or correction points then. It is true when the same text was
/// linked again to the audiobook it was unlinked from with "Keep file": the
/// preserved matches (manual ones too), correction points and reading
/// position are back in place. The caller must then NOT wipe or recompute
/// the book's data: it keeps every `manual` match row and every correction
/// point, and may only (re)compute `auto` rows for audio chapters that have
/// no row, or refresh the `auto` rows when the audio chapters changed.
typedef ChapterMatchRecomputer = FutureOr<void> Function(
  String bookId,
  CompanionTextLink text,
  bool restored,
);

/// What a link ended with.
sealed class CompanionLinkOutcome {
  const CompanionLinkOutcome();
}

/// The text is the link of the book.
final class CompanionLinked extends CompanionLinkOutcome {
  const CompanionLinked({
    required this.link,
    this.replaced,
    this.matchHookFailed = false,
    this.restored = false,
  });

  /// The new link (as stored).
  final CompanionTextLink link;

  /// The text this link replaced, now an unlinked text; null on a first
  /// link.
  final CompanionTextLink? replaced;

  /// The [ChapterMatchRecomputer] threw; the link stands.
  final bool matchHookFailed;

  /// The text was linked again to the audiobook it was kept from, and its
  /// preserved matches, correction points and reading position are back.
  final bool restored;

  @override
  String toString() => 'CompanionLinked(${link.id}, replaced: ${replaced?.id})';
}

/// The book already has [existing] and the caller did not confirm the
/// replacement; nothing was copied, read or changed.
final class CompanionLinkNeedsConfirmation extends CompanionLinkOutcome {
  const CompanionLinkNeedsConfirmation(this.existing);

  final CompanionTextLink existing;

  @override
  String toString() => 'CompanionLinkNeedsConfirmation(${existing.id})';
}

/// The ingest did not store the text (refused, no space, cancelled or
/// failed); the book's link and every file are as before.
final class CompanionLinkNotStored extends CompanionLinkOutcome {
  const CompanionLinkNotStored(this.ingest);

  final TextIngestOutcome ingest;

  @override
  String toString() => 'CompanionLinkNotStored($ingest)';
}

/// The book does not exist (or is a folder); nothing was stored.
final class CompanionLinkBookMissing extends CompanionLinkOutcome {
  const CompanionLinkBookMissing(this.bookId);

  final String bookId;

  @override
  String toString() => 'CompanionLinkBookMissing($bookId)';
}

/// The unlinked text to link is not there: no such row, it is linked
/// already, or its file is gone.
final class CompanionLinkTextUnavailable extends CompanionLinkOutcome {
  const CompanionLinkTextUnavailable(this.textId);

  final String textId;

  @override
  String toString() => 'CompanionLinkTextUnavailable($textId)';
}

/// A running link: progress while the file is copied and converted, and the
/// outcome.
final class CompanionLinkTask {
  CompanionLinkTask._(this.events, this.outcome);

  /// The pipeline's events (a broadcast stream; listen right after the call
  /// returns). Closed when [outcome] completes.
  final Stream<TextIngestEvent> events;

  /// What the link ended with.
  final Future<CompanionLinkOutcome> outcome;
}

/// What the user chose when unlinking.
enum UnlinkChoice {
  /// The text stays on the device as an unlinked text.
  keepFile,

  /// The file and its converted cache are removed.
  deleteFile,
}

/// What an unlink ended with.
sealed class CompanionUnlinkOutcome {
  const CompanionUnlinkOutcome();
}

/// The book has no linked text; nothing changed.
final class CompanionNothingToUnlink extends CompanionUnlinkOutcome {
  const CompanionNothingToUnlink();
}

/// The link is gone.
final class CompanionUnlinked extends CompanionUnlinkOutcome {
  const CompanionUnlinked({
    required this.text,
    required this.choice,
    required this.filesRemoved,
  });

  /// The text as it was linked.
  final CompanionTextLink text;

  final UnlinkChoice choice;

  /// For [UnlinkChoice.deleteFile]: the text directory could be removed.
  /// When false the rows are gone and the directory is left behind (a
  /// storage error); true for [UnlinkChoice.keepFile].
  final bool filesRemoved;
}

/// Link, replace and unlink companion texts.
///
/// Rules (spec and design):
/// - One text per book: the unique `book_id` column enforces it; a second
///   link needs `replace: true`.
/// - Linking never touches the book's items, chapters or progress rows.
/// - Chapter matches, reading position and correction points belong to the
///   (book, text) pair. Unlinking with [UnlinkChoice.keepFile] PRESERVES
///   them for that pair (see `preserved_book_data.dart`); linking the same
///   text to the same book restores them. They are deleted when the file is
///   deleted, when the book is deleted (library delete flow), and when
///   another text takes the book's link (link or replace), in the
///   transaction that changes the link. Linking the kept text to a
///   different book starts fresh for that pair.
class CompanionTextService {
  CompanionTextService({
    required LibraryDatabase database,
    required this._pipeline,
    required ImportFileSystem fileSystem,
    required StorageRoot storageRoot,
    this.onLinked,
    DateTime Function()? clock,
  }) : _db = database,
       _fs = fileSystem,
       _resolver = StorageResolver(storageRoot),
       _now = clock ?? DateTime.now;

  final LibraryDatabase _db;
  final TextIngestPipeline _pipeline;
  final ImportFileSystem _fs;
  final StorageResolver _resolver;
  final DateTime Function() _now;

  /// The matching hook; see [ChapterMatchRecomputer].
  final ChapterMatchRecomputer? onLinked;

  /// Removes what a crash left (staging directories, text directories whose
  /// rows never committed) and the text folders no row refers to (any
  /// unlinked or linked text keeps its folder). A failed removal leaves the
  /// library's `PendingDelete/text-<id>` marker and never throws; the next
  /// start retries it. Call once when the app starts, before any link.
  Future<TextStaleReport> start() async {
    final report = await _pipeline.cleanUpStale(isCommitted: _isCommitted);
    await _sweepOrphans();
    return report;
  }

  Future<bool> _isCommitted(String textId) async {
    final row = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.id.equals(textId))).getSingleOrNull();
    return row != null;
  }

  /// Removes the text folders no row refers to, and retries the removals an
  /// earlier start could not finish (markers `PendingDelete/text-<id>`).
  Future<void> _sweepOrphans() async {
    final orphans = await _pipeline.unreferencedTextDirectories(
      isReferenced: _isCommitted,
    );
    for (final textId in orphans) {
      await _removeTextFolder(textId);
    }
    for (final textId in await _pendingTextIds()) {
      if (await _isCommitted(textId)) continue;
      await _removeTextFolder(textId);
    }
  }

  /// Deletes `Texts/<textId>` under the library's marker, so a failure
  /// leaves the marker for the next start.
  Future<void> _removeTextFolder(String textId) async {
    final marker = _resolver.resolve(
      RelativePath.parse(
        '${LibraryDeleter.pendingDirectory}/${LibraryDeleter.textMarkerPrefix}$textId',
      ),
    );
    try {
      await _writeMarker(marker);
      await _pipeline.removeTextDirectory(textId);
      await _fs.delete(marker);
    } on Object {
      // The marker stays; the next start retries.
    }
  }

  Future<void> _writeMarker(String path) async {
    await _fs.createDirectory(
      _resolver.resolve(RelativePath.parse(LibraryDeleter.pendingDirectory)),
      recursive: true,
    );
    try {
      await (await _fs.createWrite(path)).close();
    } on ImportIoException catch (e) {
      if (e.kind != ImportIoErrorKind.alreadyExists) rethrow;
    }
  }

  Future<List<String>> _pendingTextIds() async {
    final dir = _resolver.resolve(
      RelativePath.parse(LibraryDeleter.pendingDirectory),
    );
    final ids = <String>[];
    for (final name in await _fs.list(dir)) {
      if (!name.startsWith(LibraryDeleter.textMarkerPrefix)) continue;
      final id = name.substring(LibraryDeleter.textMarkerPrefix.length);
      if (RelativePath.tryParse('${TextIngestLayout.textsDirectory}/$id') !=
          null) {
        ids.add(id);
      }
    }
    return ids;
  }

  /// The text linked to [bookId], or null.
  Future<CompanionTextLink?> linkOf(String bookId) async {
    final row = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    return row == null ? null : _toLink(row);
  }

  /// A stored text by id (linked or not), or null.
  Future<CompanionTextLink?> textById(String textId) async {
    final row = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.id.equals(textId))).getSingleOrNull();
    return row == null ? null : _toLink(row);
  }

  /// Texts stored on the device that are linked to no audiobook, newest
  /// first (spec "Unlinked texts on this device").
  Future<List<CompanionTextLink>> unlinkedTexts() async {
    final rows =
        await (_db.select(_db.companionTexts)
              ..where((t) => t.bookId.isNull())
              ..orderBy([
                (t) => OrderingTerm.desc(t.importedAt),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    return [for (final row in rows) _toLink(row)];
  }

  /// Copies, validates and converts [source] and links it to [bookId].
  ///
  /// When the book has a link already and [replace] is false the answer is
  /// [CompanionLinkNeedsConfirmation] and nothing starts. With [replace] the
  /// new text is validated fully first; the old link is changed only in the
  /// final transaction, so any failure or cancel leaves it and its files
  /// intact. The replaced text becomes an unlinked text.
  CompanionLinkTask link(
    TextIngestSource source, {
    required String bookId,
    bool replace = false,
    TextSourceKind sourceKind = TextSourceKind.device,
    String? pluginId,
    String? pluginItemId,
    ImportCancelToken? cancelToken,
  }) {
    final events = StreamController<TextIngestEvent>.broadcast();
    final outcome = _link(
      source,
      bookId: bookId,
      replace: replace,
      sourceKind: sourceKind,
      pluginId: pluginId,
      pluginItemId: pluginItemId,
      cancelToken: cancelToken,
      events: events,
    ).whenComplete(events.close);
    return CompanionLinkTask._(events.stream, outcome);
  }

  /// Links the unlinked text [textId] to [bookId] without copying or
  /// downloading anything (spec "Link an unlinked text").
  Future<CompanionLinkOutcome> linkUnlinkedText(
    String textId, {
    required String bookId,
    bool replace = false,
  }) async {
    final early = await _precheck(bookId, replace);
    if (early != null) return early;
    final text = await textById(textId);
    if (text == null ||
        text.isLinked ||
        await _fs.stat(_resolver.resolve(_originalOf(text))) == null) {
      return CompanionLinkTextUnavailable(textId);
    }
    final _Swap swap;
    try {
      swap = await _db.transaction(
        () => _swapIn(bookId, replace: replace, existingTextId: textId),
      );
    } on _SwapRefused catch (refused) {
      return refused.outcome;
    }
    return _finishLink(bookId, swap);
  }

  /// Removes the link of [bookId]; the audiobook itself is untouched. With
  /// [UnlinkChoice.keepFile] the book's chapter matches, correction points
  /// and reading position are preserved for this (book, text) pair. With
  /// [UnlinkChoice.deleteFile] the row, the text directory (original and
  /// converted cache) and all derived data go, including what other books
  /// had preserved for this text.
  Future<CompanionUnlinkOutcome> unlink(
    String bookId, {
    required UnlinkChoice choice,
  }) async {
    final removed = await _db.transaction(() async {
      final row = await (_db.select(
        _db.companionTexts,
      )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
      if (row == null) return null;
      if (choice == UnlinkChoice.deleteFile) {
        await _db.dropBookDerivedData(bookId);
        await _db.dropPreservedOfText(row.id);
        await (_db.delete(
          _db.companionTexts,
        )..where((t) => t.id.equals(row.id))).go();
      } else {
        await _db.markPreserved(bookId, row.id);
        await (_db.update(_db.companionTexts)
              ..where((t) => t.id.equals(row.id)))
            .write(const CompanionTextsCompanion(bookId: Value(null)));
      }
      return _toLink(row);
    });
    if (removed == null) return const CompanionNothingToUnlink();
    var filesRemoved = true;
    if (choice == UnlinkChoice.deleteFile) {
      try {
        await _fs.delete(
          _resolver.resolve(TextIngestLayout.textDirectory(removed.id)),
        );
      } on Object {
        filesRemoved = false;
      }
    }
    return CompanionUnlinked(
      text: removed,
      choice: choice,
      filesRemoved: filesRemoved,
    );
  }

  /// Deletes the unlinked text [textId]: its row, file, converted cache and
  /// the matches, positions and correction points preserved for it (spec "Delete unlinked texts"). Returns false, changing nothing,
  /// when there is no such text or it is linked.
  Future<bool> deleteUnlinkedText(String textId) async {
    final deleted = await _db.transaction(() async {
      final n = await (_db.delete(
        _db.companionTexts,
      )..where((t) => t.id.equals(textId) & t.bookId.isNull())).go();
      if (n > 0) await _db.dropPreservedOfText(textId);
      return n;
    });
    if (deleted == 0) return false;
    try {
      await _fs.delete(
        _resolver.resolve(TextIngestLayout.textDirectory(textId)),
      );
    } on Object {
      // The row is gone; a directory left behind is only wasted space.
    }
    return true;
  }

  Future<CompanionLinkOutcome> _link(
    TextIngestSource source, {
    required String bookId,
    required bool replace,
    required TextSourceKind sourceKind,
    required String? pluginId,
    required String? pluginItemId,
    required ImportCancelToken? cancelToken,
    required StreamController<TextIngestEvent> events,
  }) async {
    final early = await _precheck(bookId, replace);
    if (early != null) return early;

    _Swap? swap;
    CompanionLinkOutcome? refusedInCommit;
    final task = _pipeline.start(
      source,
      cancelToken: cancelToken,
      onCommit: (text) async {
        try {
          swap = await _db.transaction(
            () => _swapIn(
              bookId,
              replace: replace,
              newText: text,
              sourceKind: sourceKind,
              pluginId: pluginId,
              pluginItemId: pluginItemId,
            ),
          );
        } on _SwapRefused catch (refused) {
          refusedInCommit = refused.outcome;
          rethrow;
        }
      },
    );
    final forward = task.events.listen((e) {
      if (!events.isClosed) events.add(e);
    });
    final ingest = await task.outcome;
    await forward.cancel();

    final committed = swap;
    if (ingest is TextIngestSucceeded && committed != null) {
      return _finishLink(bookId, committed);
    }
    return refusedInCommit ?? CompanionLinkNotStored(ingest);
  }

  /// The checks that need no file: the book exists, and a second link is
  /// confirmed.
  Future<CompanionLinkOutcome?> _precheck(String bookId, bool replace) async {
    if (!await _isBook(bookId)) return CompanionLinkBookMissing(bookId);
    final existing = await linkOf(bookId);
    if (existing != null && !replace) {
      return CompanionLinkNeedsConfirmation(existing);
    }
    return null;
  }

  Future<bool> _isBook(String bookId) async {
    final row = await (_db.select(
      _db.items,
    )..where((t) => t.id.equals(bookId))).getSingleOrNull();
    return row != null && row.kind == ItemKind.book;
  }

  /// Inside a transaction: moves the book's current text (if any) to the
  /// unlinked texts, drops the book's derived data (unless the same text is
  /// relinked to the book it was kept from: then it is restored) and links the new text,
  /// either [newText] (inserted) or the stored [existingTextId].
  Future<_Swap> _swapIn(
    String bookId, {
    required bool replace,
    IngestedText? newText,
    String? existingTextId,
    TextSourceKind sourceKind = TextSourceKind.device,
    String? pluginId,
    String? pluginItemId,
  }) async {
    if (!await _isBook(bookId)) {
      throw _SwapRefused(CompanionLinkBookMissing(bookId));
    }
    final old = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    if (old != null) {
      if (!replace) {
        throw _SwapRefused(CompanionLinkNeedsConfirmation(_toLink(old)));
      }
      await (_db.update(_db.companionTexts)..where((t) => t.id.equals(old.id)))
          .write(const CompanionTextsCompanion(bookId: Value(null)));
    }
    // Preserved rows survive only a relink of the very same text; any other
    // text taking the link removes them (the replaced text's own too).
    final restored =
        existingTextId != null &&
        old == null &&
        await _db.preservedTextOf(bookId) == existingTextId;
    if (restored) {
      await _db.clearPreservedMarker(bookId);
    } else {
      await _db.dropBookDerivedData(bookId);
    }
    final String linkedId;
    if (newText != null) {
      linkedId = newText.textId;
      await _db
          .into(_db.companionTexts)
          .insert(
            CompanionTextsCompanion.insert(
              id: newText.textId,
              bookId: Value(bookId),
              format: newText.format.wireName,
              title: newText.title,
              authors: Value(newText.authors),
              language: Value(newText.language),
              sourceKind: sourceKind.name,
              pluginId: Value(pluginId),
              pluginItemId: Value(pluginItemId),
              size: newText.sizeBytes,
              sha256: newText.sha256,
              convertedVersion: newText.convertedVersion,
              importedAt: _now(),
            ),
          );
    } else {
      linkedId = existingTextId!;
      final updated =
          await (_db.update(_db.companionTexts)
                ..where((t) => t.id.equals(linkedId) & t.bookId.isNull()))
              .write(CompanionTextsCompanion(bookId: Value(bookId)));
      if (updated != 1) {
        throw _SwapRefused(CompanionLinkTextUnavailable(linkedId));
      }
    }
    return _Swap(linkedId: linkedId, replacedId: old?.id, restored: restored);
  }

  Future<CompanionLinkOutcome> _finishLink(String bookId, _Swap swap) async {
    final link = (await textById(swap.linkedId))!;
    final replacedId = swap.replacedId;
    final replaced = replacedId == null ? null : await textById(replacedId);
    var hookFailed = false;
    try {
      await onLinked?.call(bookId, link, swap.restored);
    } on Object {
      hookFailed = true;
    }
    return CompanionLinked(
      link: link,
      replaced: replaced,
      matchHookFailed: hookFailed,
      restored: swap.restored,
    );
  }

  RelativePath _originalOf(CompanionTextLink text) =>
      TextIngestLayout.textDirectory(text.id)
          .join(TextStagingLayout.originalName(text.format));

  CompanionTextLink _toLink(CompanionTextRow row) => CompanionTextLink(
    id: row.id,
    bookId: row.bookId,
    format: TextFormat.fromWireName(row.format)!,
    title: row.title,
    authors: row.authors,
    language: row.language,
    sourceKind: TextSourceKind.tryParse(row.sourceKind)!,
    pluginId: row.pluginId,
    pluginItemId: row.pluginItemId,
    size: row.size,
    sha256: row.sha256,
    convertedVersion: row.convertedVersion,
    wholeBookEstimate: row.wholeBookEstimate,
    importedAt: row.importedAt,
  );
}

final class _Swap {
  const _Swap({
    required this.linkedId,
    required this.replacedId,
    required this.restored,
  });

  final String linkedId;
  final String? replacedId;
  final bool restored;
}

/// Thrown inside the link transaction to roll it back with a typed outcome.
final class _SwapRefused implements Exception {
  const _SwapRefused(this.outcome);

  final CompanionLinkOutcome outcome;
}
