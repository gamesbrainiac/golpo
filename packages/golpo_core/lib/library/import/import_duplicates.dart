/// Duplicate detection and the decision interface for skip, keep both and
/// replace (task 2.6).
///
/// What counts as a duplicate: an incoming book whose files have exactly the
/// same bytes, in the same order, as the files of a book already in the
/// library. Detection is two-step: the fast partial hash (size plus the first
/// and last 64 KiB) finds candidates through the repository, then a full
/// streaming SHA-256 of both sides confirms each file, so two different files
/// that only share size and edges are not conflated. A book with the same
/// title and author but different content is NOT a duplicate (the spec ties
/// duplicates to matching files). When a candidate's stored file is missing,
/// unreadable or of another size the candidate is not a duplicate and the
/// import proceeds: the spec is silent, and refusing to import because the
/// library lost a file would leave the user unable to repair it.
library;

import 'dart:async';

import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/linked_document_reader.dart';
import '../models.dart';
import '../storage_root.dart';
import 'content_hash.dart';
import 'import_file_system.dart';
import 'import_pipeline.dart';

/// What the user (or a policy) decides for one duplicate.
enum DuplicateChoice {
  /// Import nothing; the existing book stays untouched.
  skip,

  /// Import the incoming book as a separate book with a disambiguated title.
  keepBoth,

  /// Put the incoming files into the existing book, keeping its id, progress
  /// and place in its folder.
  replace,

  /// Stop the whole batch (the dialog was dismissed).
  cancel,
}

/// A choice together with whether it covers the rest of the batch.
final class DuplicateDecision {
  const DuplicateDecision(this.choice, {this.applyToAll = false});

  /// Skip, keep both, replace or cancel.
  final DuplicateChoice choice;

  /// When true, every later duplicate of the same batch gets [choice] without
  /// a question. Ignored for [DuplicateChoice.cancel].
  final bool applyToAll;

  @override
  bool operator ==(Object other) =>
      other is DuplicateDecision &&
      other.choice == choice &&
      other.applyToAll == applyToAll;

  @override
  int get hashCode => Object.hash(choice, applyToAll);

  @override
  String toString() =>
      'DuplicateDecision(${choice.name}${applyToAll ? ', all' : ''})';
}

/// What the dialog needs to describe one duplicate.
final class DuplicateInfo {
  const DuplicateInfo({
    required this.existing,
    required this.incomingFileNames,
    required this.incomingTitle,
  });

  /// The book already in the library.
  final LibraryBook existing;

  /// Base names of the incoming files, in play order.
  final List<String> incomingFileNames;

  /// A title for the incoming book to show, before metadata is read: the
  /// request's title or the first file's name without extension.
  final String incomingTitle;
}

/// Asked once per duplicate. The UI implements it with a dialog (task 2.12).
///
/// If the returned future never completes the import waits; cancelling the
/// batch ends the wait cleanly. If it throws, that book is rejected as an
/// unexpected error and nothing was written.
abstract interface class DuplicateResolver {
  /// Decides what to do with [info].
  Future<DuplicateDecision> resolve(DuplicateInfo info);
}

/// A resolver that always answers [choice]; for non-interactive imports.
final class FixedDuplicateResolver implements DuplicateResolver {
  const FixedDuplicateResolver(this.choice);

  /// The answer to every duplicate.
  final DuplicateChoice choice;

  @override
  Future<DuplicateDecision> resolve(DuplicateInfo info) async =>
      DuplicateDecision(choice);
}

/// Wraps a resolver for the length of one batch: once a decision carries
/// "apply to all", later duplicates get it without asking.
final class ApplyToAllResolver implements DuplicateResolver {
  ApplyToAllResolver(this._inner);

  final DuplicateResolver _inner;
  DuplicateChoice? _sticky;
  int _asked = 0;
  int _answeredAutomatically = 0;

  /// How many times the wrapped resolver was asked.
  int get asked => _asked;

  /// How many duplicates were answered by an earlier "apply to all".
  int get answeredAutomatically => _answeredAutomatically;

  @override
  Future<DuplicateDecision> resolve(DuplicateInfo info) async {
    final sticky = _sticky;
    if (sticky != null) {
      _answeredAutomatically++;
      return DuplicateDecision(sticky, applyToAll: true);
    }
    _asked++;
    final decision = await _inner.resolve(info);
    if (decision.applyToAll && decision.choice != DuplicateChoice.cancel) {
      _sticky = decision.choice;
    }
    return decision;
  }
}

/// A confirmed duplicate: the existing book and its files.
final class DuplicateMatch {
  const DuplicateMatch({required this.book, required this.files});

  /// The existing book.
  final LibraryBook book;

  /// Its files in play order, as stored.
  final List<BookFile> files;
}

/// Finds the existing book an incoming plan duplicates.
///
/// Linked files, incoming or stored, are read through their descriptors
/// ([documentAccess] and [linkedReader]); a stored linked file that cannot
/// be opened (access removed, file gone) makes its book no duplicate, like a
/// missing copied file.
final class DuplicateDetector {
  DuplicateDetector({
    required LibraryRepository repository,
    required StorageRoot storageRoot,
    required ImportFileSystem fileSystem,
    this.fullHashChunkSize = 1024 * 1024,
    DocumentAccess? documentAccess,
    this._linkedReader,
  }) : _repo = repository,
       _resolver = StorageResolver(storageRoot),
       _fs = fileSystem,
       _access = documentAccess;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;
  final DocumentAccess? _access;
  final LinkedDocumentReader? _linkedReader;

  /// Read size of the confirming full hash.
  final int fullHashChunkSize;

  /// The first confirmed duplicate of [plan], or null. [isCancelled] is
  /// checked between files so a cancel does not wait for a whole book.
  Future<DuplicateMatch?> find(
    ImportPlan plan, {
    bool Function()? isCancelled,
  }) async {
    final candidates = await _repo.findBooksByContentHash(plan.contentHash);
    for (final candidate in candidates) {
      if (candidate.id == plan.bookId) continue;
      final details = await _repo.getBook(candidate.id);
      if (details == null) continue;
      if (await _confirm(plan, details, isCancelled)) {
        return DuplicateMatch(book: details.book, files: details.files);
      }
    }
    return null;
  }

  Future<bool> _confirm(
    ImportPlan plan,
    BookDetails existing,
    bool Function()? isCancelled,
  ) async {
    if (existing.files.length != plan.files.length) return false;
    final dir = ImportLayout.bookDirectory(existing.book.id);
    for (var i = 0; i < plan.files.length; i++) {
      if (isCancelled?.call() ?? false) return false;
      final incoming = plan.files[i];
      final stored = existing.files[i];
      final storedLink = stored.link;
      if (storedLink != null) {
        final b = await _linkedFullHash(
          storedLink.documentUri,
          incoming.sizeBytes,
        );
        if (b == null) return false;
        final a = await _incomingFullHash(incoming);
        if (a == null || a != b) return false;
        continue;
      }
      final String? path;
      try {
        path = _resolver.tryResolveStored(
          '${dir.value}/${stored.relativePath}',
        );
      } on LibraryException {
        return false;
      }
      if (path == null) return false;
      try {
        final info = await _fs.stat(path);
        if (info == null || !info.isFile) return false;
        if (info.sizeBytes != incoming.sizeBytes) return false;
        final a = await _incomingFullHash(incoming);
        if (a == null) return false;
        final b = await fullContentHash(
          _fs,
          path,
          info.sizeBytes,
          chunkSize: fullHashChunkSize,
        );
        if (a != b) return false;
      } on ImportIoException {
        // A missing or unreadable stored file: not a duplicate. An unreadable
        // incoming file is reported by the copy step that follows.
        return false;
      }
    }
    return true;
  }

  /// The full hash of an incoming file, read by path or, when linked,
  /// through its descriptor; null when a linked one cannot be read.
  Future<String?> _incomingFullHash(ImportSourceFile incoming) async {
    if (incoming.link == null) {
      return fullContentHash(
        _fs,
        incoming.path,
        incoming.sizeBytes,
        chunkSize: fullHashChunkSize,
      );
    }
    return _linkedFullHash(incoming.path, incoming.sizeBytes);
  }

  /// The full hash of the linked document [uri] when its size is
  /// [expectedSize]; null when it cannot be opened or read, or has another
  /// size. The descriptor is closed on every path.
  Future<String?> _linkedFullHash(String uri, int expectedSize) async {
    final access = _access;
    final reader = _linkedReader;
    if (access == null || reader == null) return null;
    try {
      final doc = await access.open(uri);
      try {
        if (doc.sizeBytes != expectedSize) return null;
        final chunks = reader.chunks(uri, doc);
        try {
          return await fullContentHashOf(
            chunks,
            doc.sizeBytes,
            chunkSize: fullHashChunkSize,
          );
        } finally {
          await chunks.close();
        }
      } finally {
        await access.close(doc.handle);
      }
    } on DocumentException {
      return null;
    } on ImportIoException {
      return null;
    }
  }
}

/// Picks a display title for a book kept next to its duplicate: [title], or
/// `title (2)`, `title (3)` and so on, the first that none of [taken] has
/// (compared case-insensitively). The original is never touched.
String disambiguateTitle(String title, Iterable<String> taken) {
  final used = {for (final t in taken) t.trim().toLowerCase()};
  if (!used.contains(title.trim().toLowerCase())) return title;
  for (var n = 2; ; n++) {
    final candidate = '$title ($n)';
    if (!used.contains(candidate.toLowerCase())) return candidate;
  }
}
