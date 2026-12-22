/// A library stand-in for hand-off tests (task 3.14): the contract of
/// `CompletedDownloadImporter.addCompletedDownload` over memory. The same
/// key is a repeat, the same book id under another key collides, a commit
/// moves the staged files out of staging, and a test can script failures or
/// stop the process between the commit and the confirmation.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

import 'import_test_file_systems.dart';

/// The library of the fake service.
final class FakeImportService {
  FakeImportService(this.staging);

  /// Where staged files live; a commit deletes them from here.
  final MemoryImportFileSystem staging;

  /// Every call, in order.
  final List<CompletedDownload> calls = [];

  /// Committed books by book id, with the call that made them.
  final Map<String, CompletedDownload> books = {};

  /// Book id by idempotency key.
  final Map<String, String> keys = {};

  /// Files "copied into the library", by book id (no file twice).
  final Map<String, List<String>> libraryFiles = {};

  /// Answers to give before behaving normally: each throws or returns.
  final List<FutureOr<CompletedDownloadResult> Function()> script = [];

  /// When set, a commit then waits on it (a process death before the
  /// confirmation reaches the caller).
  Future<void>? diesAfterCommit;

  /// When set, a call waits on it before doing anything.
  Future<void>? gate;

  /// Completes when the first commit happened.
  final committed = Completer<void>();

  Future<CompletedDownloadResult> add(CompletedDownload d) async {
    calls.add(d);
    final g = gate;
    if (g != null) await g;
    if (script.isNotEmpty) return script.removeAt(0)();
    final earlier = keys[d.idempotencyKey];
    if (earlier != null) {
      await d.onCommitted?.call();
      await _removeStaged(d);
      return CompletedDownloadAdded(
        book: _book(books[earlier]!),
        repeated: true,
      );
    }
    if (books.containsKey(d.bookId)) {
      return const CompletedDownloadFailed(RejectionReason.otherError, [
        ImportFailure(
          kind: ImportFailureKind.destinationCollision,
          message: 'The library already has an item with that id.',
        ),
      ]);
    }
    books[d.bookId] = d;
    keys[d.idempotencyKey] = d.bookId;
    libraryFiles[d.bookId] = List.of(d.files);
    if (!committed.isCompleted) committed.complete();
    final dies = diesAfterCommit;
    if (dies != null) await dies;
    await d.onCommitted?.call();
    await _removeStaged(d);
    return CompletedDownloadAdded(book: _book(d));
  }

  Future<void> _removeStaged(CompletedDownload d) async {
    for (final p in d.files) {
      await staging.delete(p);
    }
  }

  LibraryBook _book(CompletedDownload d) => LibraryBook(
    id: d.bookId,
    parentId: d.parentId,
    sortOrder: 0,
    title: d.title ?? 'untitled',
    addedAt: DateTime.utc(2026, 12, 1),
    author: d.author,
    sourceId: d.sourceId,
    sourceUrl: d.sourceUrl,
  );

  /// The library's books as the library list shows them.
  List<LibraryBook> get libraryBooks => [
    for (final d in books.values) _book(d),
  ];
}

/// A result of a rejected import of [kind].
CompletedDownloadResult failedImport(ImportFailureKind kind) =>
    CompletedDownloadFailed(RejectionReason.otherError, [
      ImportFailure(kind: kind, message: 'scripted'),
    ]);
