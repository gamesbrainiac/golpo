/// Reconnecting a book to files the user picks again after they went missing
/// (add-library, "Relocate the file").
library;

import '../availability/book_availability.dart';
import '../availability/library_availability.dart';
import '../import/chunked_copy.dart';
import '../import/import_cancel_token.dart';
import '../import/import_file_system.dart';
import '../import/import_pipeline.dart';
import '../import/import_rejection.dart';
import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/linked_document_reader.dart';
import '../metadata_reader.dart';
import '../models.dart';
import '../relative_path.dart';
import '../storage_root.dart';
import 'linked_relocator.dart';

/// What happened to one picked file.
sealed class RelocateOutcome {
  const RelocateOutcome();
}

/// The file was copied to the stored path of part [fileIndex] and the part is
/// available again.
final class RelocatedPart extends RelocateOutcome {
  const RelocatedPart(this.fileIndex);

  /// `BookFile.index` of the part that was reconnected.
  final int fileIndex;
}

/// The file is a supported audio file but neither its name nor its duration
/// matches part [fileIndex]: nothing was copied. Ask the user, then run
/// [LibraryRelocator.relocate] again with the file in `confirmed`.
final class RelocateNeedsConfirmation extends RelocateOutcome {
  const RelocateNeedsConfirmation(this.fileIndex);

  /// The part the file would reconnect.
  final int fileIndex;
}

/// The file cannot be used; nothing changed.
final class RelocateRejected extends RelocateOutcome {
  const RelocateRejected(this.reason, this.message);

  /// Why, in the words of the import summary ("unsupported", "unreadable
  /// audio", ...), or [RejectionReason.otherError] for a format mismatch.
  final RejectionReason reason;

  /// A sentence for the user, never a path.
  final String message;
}

/// The file does not belong to any missing part of the book (its name matches
/// none, another pick already claimed the part, or the part is present); nothing
/// changed.
final class RelocateUnmatched extends RelocateOutcome {
  const RelocateUnmatched();
}

/// Copying failed (out of space, write error, source changed); the temporary
/// copy was removed and the book is unchanged.
final class RelocateFailed extends RelocateOutcome {
  const RelocateFailed(this.reason);

  /// [RejectionReason.storageFull], [RejectionReason.otherError], or a source
  /// problem such as [RejectionReason.unreadableSource].
  final RejectionReason reason;
}

/// The user cancelled while the file was copying; the temporary copy is gone.
final class RelocateCancelled extends RelocateOutcome {
  const RelocateCancelled();
}

/// One picked file and its outcome.
final class RelocateItem {
  const RelocateItem({
    required this.sourcePath,
    required this.fileName,
    required this.outcome,
  });

  /// The picked path.
  final String sourcePath;

  /// Its base name.
  final String fileName;

  /// What happened to it.
  final RelocateOutcome outcome;
}

/// The result of [LibraryRelocator.relocate].
final class RelocateReport {
  const RelocateReport({required this.bookFound, required this.items});

  /// False when the book does not exist (any more); [items] is empty.
  final bool bookFound;

  /// One entry per picked file, in the order they were given.
  final List<RelocateItem> items;

  /// How many parts were reconnected.
  int get relocatedCount =>
      items.where((i) => i.outcome is RelocatedPart).length;

  /// The picks that need the user's confirmation.
  List<RelocateItem> get needingConfirmation => [
    for (final i in items)
      if (i.outcome is RelocateNeedsConfirmation) i,
  ];

  /// The picks that were rejected, not matched or failed.
  List<RelocateItem> get problems => [
    for (final i in items)
      if (i.outcome is RelocateRejected ||
          i.outcome is RelocateUnmatched ||
          i.outcome is RelocateFailed)
        i,
  ];

  /// Whether the user cancelled.
  bool get wasCancelled => items.any((i) => i.outcome is RelocateCancelled);
}

/// Byte progress of a relocation.
final class RelocateProgress {
  const RelocateProgress({
    required this.fileName,
    required this.bytesDone,
    required this.bytesTotal,
  });

  /// The file being copied.
  final String fileName;

  /// Bytes copied of this file.
  final int bytesDone;

  /// Size of this file.
  final int bytesTotal;
}

/// Copies files the user picks again into the stored place of a book's
/// missing parts.
///
/// What is checked, in order, for every pick:
/// 1. the pick must be a supported, readable audio file (the import
///    preflight: extension, header, tags), else it is rejected with the
///    import's reason;
/// 2. it must be the same format as the part it replaces (the stored name
///    keeps its extension, so a `.m4b` pick never lands under a `.mp3`
///    name);
/// 3. it must be plausibly the same part: its file name equals the stored
///    one (ignoring case), or its duration is within [durationTolerance] of
///    the stored duration. Otherwise nothing is copied and the pick is
///    reported as needing the user's confirmation.
///
/// Matching: each pick is matched to a missing part by file name. A single
/// pick that matches no name goes to the only missing part, or to the one
/// missing part whose duration it matches; otherwise it is reported as
/// unmatched. Picks that match nothing never block the others.
///
/// A copy goes to a temporary name in the part's directory and is renamed
/// into place, so a failed or cancelled copy leaves nothing behind and a
/// present file is never replaced. Database rows (progress, chapters,
/// metadata, bookmarks) are not touched: the book keeps its identity and
/// stored paths, and [availability] is re-checked so the row updates.
final class LibraryRelocator {
  LibraryRelocator({
    required LibraryRepository repository,
    required this._resolver,
    required ImportFileSystem fileSystem,
    required CopyEngine copyEngine,
    required MetadataReader metadataReader,
    this.availability,
    this._documents,
    this._linkedReader,
    this.durationTolerance = const Duration(seconds: 2),
    this.chunkSize = defaultCopyChunkSize,
  }) : _repo = repository,
       _fs = fileSystem,
       _engine = copyEngine,
       _reader = metadataReader,
       _preflight = ImportPreflight(
         fileSystem: fileSystem,
         metadataReader: metadataReader,
       );

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;
  final CopyEngine _engine;
  final MetadataReader _reader;
  final ImportPreflight _preflight;
  final DocumentAccess? _documents;
  final LinkedDocumentReader? _linkedReader;

  /// Re-checked after parts were reconnected, so the list row updates.
  final LibraryAvailability? availability;

  /// How far a pick's duration may differ from the stored one and still
  /// count as the same part.
  final Duration durationTolerance;

  /// Copy chunk size.
  final int chunkSize;

  /// Reconnects the missing parts of [bookId] with the files at [sources].
  /// [confirmed] lists picks the user accepted although they look different
  /// (see [RelocateNeedsConfirmation]). Never throws for file-system
  /// problems.
  Future<RelocateReport> relocate({
    required String bookId,
    required List<String> sources,
    Set<String> confirmed = const {},
    ImportCancelToken? cancelToken,
    void Function(RelocateProgress progress)? onProgress,
  }) async {
    final details = await _repo.getBook(bookId);
    if (details == null) {
      return const RelocateReport(bookFound: false, items: []);
    }
    final token = cancelToken ?? ImportCancelToken();
    final missing = await _missingParts(details);
    final claimed = <int>{};
    final outcomes = List<RelocateOutcome?>.filled(sources.length, null);

    // Pass 1: match by file name.
    final assigned = <int, BookFile>{};
    for (var i = 0; i < sources.length; i++) {
      final name = _baseName(sources[i]).toLowerCase();
      for (final part in missing) {
        if (!claimed.contains(part.index) &&
            _baseName(part.relativePath).toLowerCase() == name) {
          claimed.add(part.index);
          assigned[i] = part;
          break;
        }
      }
    }
    // Pass 2: a single pick that matches no name.
    if (sources.length == 1 && assigned.isEmpty && missing.isNotEmpty) {
      if (missing.length == 1) {
        assigned[0] = missing.single;
      } else {
        final duration = await _durationOf(sources.single);
        final close = [
          for (final part in missing)
            if (duration != null && _closeEnough(duration, part)) part,
        ];
        if (close.length == 1) assigned[0] = close.single;
      }
    }

    for (var i = 0; i < sources.length; i++) {
      final part = assigned[i];
      if (part == null) {
        outcomes[i] = const RelocateUnmatched();
        continue;
      }
      if (token.isCancelled) {
        outcomes[i] = const RelocateCancelled();
        continue;
      }
      outcomes[i] = await _relocateOne(
        details: details,
        part: part,
        source: sources[i],
        confirmed: confirmed.contains(sources[i]),
        token: token,
        onProgress: onProgress,
      );
    }
    final report = RelocateReport(
      bookFound: true,
      items: [
        for (var i = 0; i < sources.length; i++)
          RelocateItem(
            sourcePath: sources[i],
            fileName: _baseName(sources[i]),
            outcome: outcomes[i]!,
          ),
      ],
    );
    if (report.relocatedCount > 0) {
      try {
        await availability?.checkBook(bookId);
      } on Object {
        // The next check (scan or tap) updates the row.
      }
    }
    return report;
  }

  /// "Find the file" for a linked book (add-library design L7): links the
  /// documents the user picked again, or the parts found under a re-picked
  /// folder, in place of the missing ones. Nothing is copied; the new
  /// grants are in place before the old ones that no part uses any more are
  /// released; progress, chapters and metadata are untouched.
  ///
  /// Give [documentUris] (the picker already took a persisted grant on each)
  /// or, for a folder book, [treeUri]. [RelocateItem.sourcePath] is the
  /// document URI. Needs `documentAccess` (and `linkedReader` for the
  /// duration check); without it every pick fails. Never throws.
  Future<RelocateReport> relocateLinked({
    required String bookId,
    List<String> documentUris = const [],
    String? treeUri,
    Set<String> confirmed = const {},
    ImportCancelToken? cancelToken,
  }) =>
      LinkedRelocator(
        repository: _repo,
        documents: _documents,
        reader: _linkedReader,
        durationTolerance: durationTolerance,
        availability: availability,
      ).relocate(
        bookId: bookId,
        documentUris: documentUris,
        treeUri: treeUri,
        confirmed: confirmed,
        token: cancelToken ?? ImportCancelToken(),
      );

  Future<List<BookFile>> _missingParts(BookDetails details) async {
    final missing = <BookFile>[];
    for (final file in details.files) {
      final path = _resolver.tryResolveStored(
        bookFileStoredPath(details.book.id, file.relativePath),
      );
      if (path == null) continue; // An invalid stored path is never written.
      final info = await _stat(path);
      if (info == null || !info.isFile) missing.add(file);
    }
    return missing;
  }

  Future<ImportEntryInfo?> _stat(String path) async {
    try {
      return await _fs.stat(path);
    } on ImportIoException {
      return null;
    }
  }

  Future<Duration?> _durationOf(String path) async {
    try {
      return (await _reader.read(path)).duration;
    } on Object {
      return null;
    }
  }

  bool _closeEnough(Duration duration, BookFile part) {
    if (part.durationMs <= 0) return false;
    final stored = Duration(milliseconds: part.durationMs);
    return (duration - stored).abs() <= durationTolerance;
  }

  Future<RelocateOutcome> _relocateOne({
    required BookDetails details,
    required BookFile part,
    required String source,
    required bool confirmed,
    required ImportCancelToken token,
    required void Function(RelocateProgress progress)? onProgress,
  }) async {
    final fileName = _baseName(source);
    final format = AudioFormat.fromExtension(fileName);
    final info = await _stat(source);
    if (info == null) {
      return RelocateRejected(
        RejectionReason.fileMissing,
        '"$fileName" was not found.',
      );
    }
    if (!info.isFile) {
      return RelocateRejected(
        RejectionReason.unreadableSource,
        '"$fileName" cannot be read.',
      );
    }
    if (format == null) {
      return RelocateRejected(
        RejectionReason.unsupportedFormat,
        '"$fileName" is not a supported audio file.',
      );
    }
    final failure = await _preflight.check(
      ImportSourceFile(
        index: 0,
        path: source,
        fileName: fileName,
        format: format,
        sizeBytes: info.sizeBytes,
      ),
    );
    if (failure != null) {
      return RelocateRejected(
        RejectionReason.fromFailure(failure),
        failure.message,
      );
    }
    final storedFormat = AudioFormat.fromExtension(part.relativePath);
    if (storedFormat != null && storedFormat != format) {
      return RelocateRejected(
        RejectionReason.otherError,
        '"$fileName" is a different kind of audio file from the one it '
        'would replace (${storedFormat.name}).',
      );
    }
    final nameMatches =
        _baseName(part.relativePath).toLowerCase() == fileName.toLowerCase();
    if (!nameMatches && !confirmed) {
      final duration = await _durationOf(source);
      if (duration == null || !_closeEnough(duration, part)) {
        return RelocateNeedsConfirmation(part.index);
      }
    }
    return _copyIntoPlace(
      details,
      part,
      source,
      info.sizeBytes,
      token,
      (bytes) => onProgress?.call(
        RelocateProgress(
          fileName: fileName,
          bytesDone: bytes,
          bytesTotal: info.sizeBytes,
        ),
      ),
    );
  }

  Future<RelocateOutcome> _copyIntoPlace(
    BookDetails details,
    BookFile part,
    String source,
    int sizeBytes,
    ImportCancelToken token,
    void Function(int bytes) onBytes,
  ) async {
    final stored = RelativePath.tryParse(
      bookFileStoredPath(details.book.id, part.relativePath),
    );
    final dirRel = stored == null || stored.segments.length < 2
        ? null
        : RelativePath.tryParse(
            stored.segments.take(stored.segments.length - 1).join('/'),
          );
    if (stored == null || dirRel == null) {
      return const RelocateFailed(RejectionReason.otherError);
    }
    final String finalAbs;
    final String dirAbs;
    final String tempAbs;
    try {
      finalAbs = _resolver.resolve(stored);
      dirAbs = _resolver.resolve(dirRel);
      tempAbs = _resolver.resolve(
        dirRel.join(
          ImportLayout.tempName(
            'relocate${DateTime.now().microsecondsSinceEpoch}',
            part.index,
          ),
        ),
      );
    } on LibraryException {
      return const RelocateFailed(RejectionReason.otherError);
    }
    try {
      // Never overwrite: a file that appeared meanwhile stays.
      if (await _fs.stat(finalAbs) != null) {
        return const RelocateUnmatched();
      }
      await _fs.createDirectory(dirAbs, recursive: true);
      final root = await _fs.resolveLinks(_resolver.root.path);
      final realDir = await _fs.resolveLinks(dirAbs);
      if (!realDir.startsWith('$root/') && !realDir.startsWith('$root\\')) {
        return const RelocateFailed(RejectionReason.otherError);
      }
    } on ImportIoException catch (e) {
      return RelocateFailed(_reasonOf(e));
    }
    final copied = await _engine.copy(
      CopyJob(
        source: source,
        destination: tempAbs,
        expectedBytes: sizeBytes,
        chunkSize: chunkSize,
      ),
      cancelToken: token,
      onProgress: onBytes,
    );
    switch (copied) {
      case CopyCancelled():
        return const RelocateCancelled();
      case CopyFailed(:final error, :final duringRead, :final sourceChanged):
        if (sourceChanged || duringRead) {
          return const RelocateFailed(RejectionReason.unreadableSource);
        }
        return RelocateFailed(_reasonOf(error));
      case CopyCompleted():
        break;
    }
    try {
      if (token.isCancelled) {
        await _quietly(() => _fs.delete(tempAbs));
        return const RelocateCancelled();
      }
      if (await _fs.stat(finalAbs) != null) {
        await _quietly(() => _fs.delete(tempAbs));
        return const RelocateUnmatched();
      }
      await _fs.rename(tempAbs, finalAbs);
    } on ImportIoException catch (e) {
      await _quietly(() => _fs.delete(tempAbs));
      return RelocateFailed(_reasonOf(e));
    }
    return RelocatedPart(part.index);
  }

  static RejectionReason _reasonOf(ImportIoException e) =>
      e.kind == ImportIoErrorKind.storageFull
      ? RejectionReason.storageFull
      : RejectionReason.otherError;

  static Future<void> _quietly(Future<void> Function() action) async {
    try {
      await action();
    } on Object {
      // Stale temp copies are removed by the next start-up cleanup.
    }
  }

  static String _baseName(String path) {
    final i = path.lastIndexOf(RegExp(r'[/\\]'));
    return i < 0 ? path : path.substring(i + 1);
  }
}
