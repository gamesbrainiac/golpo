/// The single import entry point for completed downloads (task 2.9).
///
/// The download manager (add-search-and-downloads) calls
/// [CompletedDownloadImporter.addCompletedDownload] once per finished book.
/// The contract it can rely on:
///
/// - The book gets the id the manager assigned at enqueue, so positions and
///   bookmarks stored under it stay valid.
/// - The same idempotency key never adds a second book: a repeat returns the
///   first result and changes nothing, also across a restart (the key is
///   remembered in the settings table) and while the first call still runs.
/// - The staged files are copied once into the library's storage (the
///   pipeline's chunked copy) and deleted from the staging directory only
///   after the book is committed, so the hand-off is a move that a retry can
///   finish. Any failure leaves the staged files untouched. Between the
///   commit and that deletion [CompletedDownload.onCommitted] is awaited
///   (also when a repeat finishes an earlier move), so a player still
///   reading the staged files can move to the library copy first.
/// - Supplied title, author and cover fill gaps only: tags read from the
///   files win; a title or cover is never written over a user's edit
///   because the book is new.
/// - The same checks as for a picked file apply: unsupported or unreadable
///   audio, missing files, a full device and duplicates by content hash.
library;

import 'dart:async';

import '../library_repository.dart';
import '../models.dart';
import '../settings_store.dart';
import 'import_duplicates.dart';
import 'import_file_system.dart';
import 'import_models.dart';
import 'import_pipeline.dart';
import 'import_rejection.dart';

/// What the download manager hands over for one finished book.
final class CompletedDownload {
  CompletedDownload({
    required this.bookId,
    required this.idempotencyKey,
    required List<String> files,
    required this.sourceId,
    required this.sourceUrl,
    this.title,
    this.fileTitles,
    this.requestedTitleWins = false,
    this.author,
    this.coverFilePath,
    this.parentId,
    this.onCommitted,
  }) : files = List.unmodifiable(files);

  /// The book id the manager assigned at enqueue.
  final String bookId;

  /// Makes a repeated hand-off a no-op (the manager uses the entry id).
  final String idempotencyKey;

  /// The staged audio files in play order, already on the device.
  final List<String> files;

  /// The plugin id; shown as the book's source label.
  final String sourceId;

  /// The canonical link of the book at its source.
  final String sourceUrl;

  /// Title for a book whose files carry none (or, with
  /// [requestedTitleWins], the title of the book).
  final String? title;

  /// One title per file, in [files] order (null: the source gave none); the
  /// library names each file's chapter by it, or "Part N", never by the
  /// staged file's name. Null: no such list.
  final List<String?>? fileTitles;

  /// The source's [title] is the book's title even when the files' tags say
  /// otherwise: it is what the user chose in search.
  final bool requestedTitleWins;

  /// Author for a book whose files carry none.
  final String? author;

  /// An image file (JPEG or PNG) for a book whose files carry no cover. The
  /// library never fetches a cover URL.
  final String? coverFilePath;

  /// Destination folder; null for the library root.
  final String? parentId;

  /// Awaited once the library holds the book and before the staged [files]
  /// are deleted (add-search-and-downloads task 3.15: the player moves off
  /// the staged copies first). An error it throws is ignored.
  final Future<void> Function()? onCommitted;
}

/// How a hand-off ended.
sealed class CompletedDownloadResult {
  const CompletedDownloadResult();
}

/// The book is in the library.
final class CompletedDownloadAdded extends CompletedDownloadResult {
  const CompletedDownloadAdded({
    required this.book,
    this.files = const [],
    this.repeated = false,
    this.replaced = false,
    this.outcome,
  });

  /// The library book (for "replace", the existing book that took the files).
  final LibraryBook book;

  /// The imported files; empty for a [repeated] call.
  final List<ImportedFile> files;

  /// True when an earlier call with the same key already added the book.
  final bool repeated;

  /// True when the user chose to replace a duplicate with this download.
  final bool replaced;

  /// The pipeline's outcome; null for a [repeated] call.
  final ImportOutcome? outcome;
}

/// Nothing was added because the book duplicates [duplicateOf] and the
/// decision was to skip. The staged files are untouched.
final class CompletedDownloadSkipped extends CompletedDownloadResult {
  const CompletedDownloadSkipped(this.duplicateOf);

  final LibraryBook? duplicateOf;
}

/// Nothing was added. The staged files are untouched.
final class CompletedDownloadFailed extends CompletedDownloadResult {
  const CompletedDownloadFailed(this.reason, this.failures);

  /// The first failure's reason (`reason.label` is "unreadable audio",
  /// "unsupported", "file not found", "storage full", ...).
  final RejectionReason reason;

  /// Every per-file failure of the import.
  final List<ImportFailure> failures;
}

/// Answers every duplicate with "skip"; the default of the entry point.
final class _SkipDuplicates implements DuplicateResolver {
  const _SkipDuplicates();

  @override
  Future<DuplicateDecision> resolve(DuplicateInfo info) =>
      Future.value(const DuplicateDecision(DuplicateChoice.skip));
}

/// The settings key under which a hand-off's book id is remembered.
String completedDownloadSettingKey(String idempotencyKey) =>
    'download.handoff.$idempotencyKey';

/// Adds completed downloads to the library through the import pipeline.
final class CompletedDownloadImporter {
  CompletedDownloadImporter({
    required this.pipeline,
    required LibraryRepository repository,
    required this.settings,
    required ImportFileSystem fileSystem,
    DuplicateResolver? duplicateResolver,
  }) : _repo = repository,
       _fs = fileSystem,
       _resolver = duplicateResolver ?? const _SkipDuplicates();

  /// The pipeline that copies, checks and persists the book.
  final ImportPipeline pipeline;
  final LibraryRepository _repo;

  /// Where idempotency keys are remembered.
  final SettingsStore settings;
  final ImportFileSystem _fs;
  final DuplicateResolver _resolver;

  final Map<String, Future<CompletedDownloadResult>> _running = {};

  /// Adds the downloaded book (see the library comment for the contract).
  /// Never throws for an import problem: it returns the result.
  Future<CompletedDownloadResult> addCompletedDownload(
    CompletedDownload download,
  ) {
    final key = download.idempotencyKey;
    // A second call while the first runs waits for it and gets its result.
    final running = _running[key];
    if (running != null) return running.then(_asRepeat);
    final future = _add(download);
    _running[key] = future;
    return future.whenComplete(() => _running.remove(key));
  }

  CompletedDownloadResult _asRepeat(CompletedDownloadResult r) =>
      r is CompletedDownloadAdded
      ? CompletedDownloadAdded(book: r.book, repeated: true)
      : r;

  Future<CompletedDownloadResult> _add(CompletedDownload d) async {
    final earlier = await _alreadyAdded(d);
    if (earlier != null) {
      // A crash after the commit may have left staged files: finish the move.
      await _committed(d);
      await _removeStaged(d);
      return CompletedDownloadAdded(book: earlier, repeated: true);
    }
    final outcome = await pipeline.import(
      ImportRequest(
        sourcePaths: d.files,
        bookId: d.bookId,
        idempotencyKey: d.idempotencyKey,
        parentId: d.parentId,
        title: d.title,
        fileTitles: d.fileTitles,
        requestedTitleWins: d.requestedTitleWins,
        author: d.author,
        sourceId: d.sourceId,
        sourceUrl: d.sourceUrl,
        coverFilePath: d.coverFilePath,
      ),
      duplicateResolver: _resolver,
    );
    switch (outcome) {
      case ImportSucceeded(:final book, :final files):
      case ImportReplaced(:final book, :final files):
        await _remember(d, book.id);
        await _committed(d);
        await _removeStaged(d);
        return CompletedDownloadAdded(
          book: book,
          files: files,
          replaced: outcome is ImportReplaced,
          outcome: outcome,
        );
      case ImportSkipped(:final duplicateOf):
        return CompletedDownloadSkipped(duplicateOf);
      case ImportFailed(:final failures):
        return CompletedDownloadFailed(
          RejectionReason.fromFailure(failures.first),
          failures,
        );
      case ImportCancelled():
        // No cancel token is passed, so this cannot happen.
        return const CompletedDownloadFailed(RejectionReason.otherError, []);
    }
  }

  /// The book an earlier call with this key added, or null. A book that has
  /// the manager's id and this hand-off's source was committed by a call that
  /// crashed before it could remember the key.
  Future<LibraryBook?> _alreadyAdded(CompletedDownload d) async {
    final remembered = await settings.getString(
      completedDownloadSettingKey(d.idempotencyKey),
    );
    final id = remembered ?? d.bookId;
    final details = await _repo.getBook(id);
    if (details == null) return null;
    final book = details.book;
    if (remembered == null &&
        !(book.sourceId == d.sourceId && book.sourceUrl == d.sourceUrl)) {
      return null;
    }
    if (remembered == null) await _remember(d, book.id);
    return book;
  }

  Future<void> _remember(CompletedDownload d, String bookId) =>
      settings.setString(completedDownloadSettingKey(d.idempotencyKey), bookId);

  Future<void> _committed(CompletedDownload d) async {
    try {
      await d.onCommitted?.call();
    } on Object {
      // The book is committed; the hook cannot undo that.
    }
  }

  /// Deletes the staged files; one that cannot be deleted stays for the
  /// manager's own sweep.
  Future<void> _removeStaged(CompletedDownload d) async {
    for (final path in d.files) {
      try {
        await _fs.delete(path);
      } on ImportIoException {
        // Left behind harmlessly; the book is already in the library.
      }
    }
  }
}
