/// The `audiobook` hand-off handler (add-search-and-downloads task 3.14;
/// design D14; downloads spec "Hand-off to the library").
///
/// It turns a finished entry into one `addCompletedDownload` call and sorts
/// what comes back:
///
/// * added (also a repeat of an earlier call with the same key): confirmed;
///   the manager then deletes the entry's keys and marks it finished;
/// * a transient failure (the library threw, or its database or storage
///   write failed): tried again after the backoff of [transferRetryDelay]
///   (2, 4, 8, 16, 32 s, at most [DownloadLimits.maxTransferRetries]
///   times), with the staged files untouched and nothing downloaded again;
///   when the retries are used up the entry needs attention;
/// * a permanent one: [HandoffRefused] with a stable code, so the entry
///   needs attention at once and its files stay:
///   [conflictCode] (the book id is taken by something else; nothing is
///   overwritten), [storageFullCode] with [storageFullFix], [duplicateCode]
///   (the library skipped a duplicate) and the manager's `handoff-failed`
///   for any other rejection.
///
/// The library copies the staged files, commits, then deletes them, so a
/// refused or failed call leaves them in staging and a confirmed one leaves
/// them only in the library. [AudiobookHandoffHandler.new]'s
/// `onLibraryCommitted` runs between the commit and the deletion (task
/// 3.15): the player moves from the staged files to the library copy there
/// (`DownloadPlaybackHandover.libraryCommitted`), so it never points at a
/// deleted staged file.
library;

import 'dart:async';
import 'dart:convert';

import '../../library/import/completed_download.dart';
import '../../library/import/import_models.dart';
import '../search/library_duplicate.dart' show pluginBookSourceUrl;
import 'download_book_source.dart'
    show downloadCoverUrlKey, downloadFileTitlesKey;
import 'download_limits.dart';
import 'download_manager.dart' show DownloadManager;
import 'handoff_registry.dart';
import 'transfer_retry.dart';

/// The library's entry point (`CompletedDownloadImporter.addCompletedDownload`).
typedef AddCompletedDownload = Future<CompletedDownloadResult> Function(
  CompletedDownload download,
);

/// Told the book id once the library committed the book, before the staged
/// files are deleted.
typedef LibraryCommitted = Future<void> Function(String bookId);

/// Gives the committed book [bookId] the cover at [url] of plugin [pluginId],
/// through the host's checked cover fetcher (allowlist, HTTPS, size and type
/// limits). Fills a missing cover only; must not throw.
typedef BookCoverFiller = Future<void> Function(
  String bookId,
  String pluginId,
  Uri url,
);

/// Waits [duration] (a test passes an instant one).
typedef HandoffDelay = Future<void> Function(Duration duration);

/// Reason: the library already holds this book id for something else.
const handoffConflictCode = 'handoff-conflict';

/// Reason: the library has no room for the book.
const handoffStorageFullCode = 'library-storage-full';

/// Fix of [handoffStorageFullCode].
const handoffStorageFullFix = 'free-space';

/// Reason: the library skipped the book as a duplicate.
const handoffDuplicateCode = 'handoff-duplicate';

/// Hands finished audiobooks to the library.
final class AudiobookHandoffHandler implements HandoffHandler {
  AudiobookHandoffHandler({
    required AddCompletedDownload addCompletedDownload,
    HandoffDelay? delay,
    LibraryCommitted? onLibraryCommitted,
    BookCoverFiller? fillCover,
  }) : _add = addCompletedDownload,
       _fillCover = fillCover,
       _delay = delay ?? Future<void>.delayed,
       _committed = onLibraryCommitted;

  final AddCompletedDownload _add;
  final HandoffDelay _delay;
  final LibraryCommitted? _committed;
  final BookCoverFiller? _fillCover;
  final Map<String, Future<void>> _running = {};

  @override
  Future<void> handOff(HandoffRequest request) {
    // A second call for the same entry (double scheduling) shares the first.
    final key = request.idempotencyKey;
    final running = _running[key];
    if (running != null) return running;
    final future = _run(request);
    _running[key] = future;
    return future.whenComplete(() => _running.remove(key));
  }

  /// The library request for [request]: the entry's book id and key, the
  /// staged files in descriptor order, and the source recorded on the book;
  /// [onCommitted] is told the book id between commit and staged deletion.
  static CompletedDownload build(
    HandoffRequest request, {
    LibraryCommitted? onCommitted,
  }) {
    final entry = request.entry;
    final files = [...request.files]
      ..sort((a, b) => a.ordinal.compareTo(b.ordinal));
    return CompletedDownload(
      bookId: entry.bookId,
      idempotencyKey: request.idempotencyKey,
      files: [for (final f in files) f.path],
      sourceId: entry.pluginId,
      sourceUrl: pluginBookSourceUrl(entry.pluginId, entry.itemId),
      title: entry.title,
      // The title the user chose in search; the files' tags do not override
      // it (the spec is silent on precedence: the plugin's title is kept).
      requestedTitleWins: true,
      fileTitles: _fileTitles(entry.metadataJson, files.length),
      author: entry.author,
      onCommitted: onCommitted == null ? null : () => onCommitted(entry.bookId),
    );
  }

  /// The source's per-file titles from the entry's metadata: `null` for a
  /// file with none, never an index. All null when the count does not match.
  static List<String?> _fileTitles(String? metadataJson, int count) {
    final none = List<String?>.filled(count, null);
    if (metadataJson == null) return none;
    try {
      final root = jsonDecode(metadataJson);
      final raw = root is Map ? root[downloadFileTitlesKey] : null;
      if (raw is! List || raw.length != count) return none;
      return [
        for (final t in raw)
          t is String && t.trim().isNotEmpty ? t.trim() : null,
      ];
    } on FormatException {
      return none;
    }
  }

  /// The cover the entry's metadata names, after the book is in the library.
  /// A cover never fails a hand-off: any problem is ignored.
  Future<void> _cover(HandoffRequest request) async {
    final fill = _fillCover;
    final raw = request.entry.metadataJson;
    if (fill == null || raw == null) return;
    try {
      final root = jsonDecode(raw);
      final text = root is Map ? root[downloadCoverUrlKey] : null;
      final url = text is String ? Uri.tryParse(text) : null;
      if (url == null) return;
      await fill(request.entry.bookId, request.entry.pluginId, url);
    } on Object {
      // No cover is not an error.
    }
  }

  Future<void> _run(HandoffRequest request) async {
    final download = build(request, onCommitted: _committed);
    var retry = 0;
    while (true) {
      try {
        final result = await _add(download);
        switch (result) {
          case CompletedDownloadAdded():
            await _cover(request);
            return;
          case CompletedDownloadSkipped():
            throw const HandoffRefused(handoffDuplicateCode);
          case CompletedDownloadFailed(:final failures):
            final kind = failures.isEmpty ? null : failures.first.kind;
            switch (kind) {
              case ImportFailureKind.destinationCollision:
                throw const HandoffRefused(handoffConflictCode);
              case ImportFailureKind.storageFull:
                throw const HandoffRefused(
                  handoffStorageFullCode,
                  fix: handoffStorageFullFix,
                );
              case ImportFailureKind.writeFailed:
              case ImportFailureKind.persistFailed:
              case ImportFailureKind.sourceChanged:
                throw const _Transient();
              case _:
                throw const HandoffRefused(DownloadManager.handoffFailed);
            }
        }
      } on HandoffRefused {
        rethrow;
      } on Object {
        // Transient: the library threw (busy database, I/O) or reported a
        // write that may succeed later.
        final wait = transferRetryDelay(++retry);
        if (wait == null) {
          throw const HandoffRefused(DownloadManager.handoffFailed);
        }
        await _delay(wait);
      }
    }
  }
}

final class _Transient implements Exception {
  const _Transient();
}
