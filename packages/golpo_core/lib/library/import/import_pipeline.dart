/// The import pipeline core: validate, hash, copy, read metadata, persist.
library;

import 'dart:async';

import '../drift_library_repository.dart' show IdGenerator, generateUuidV4;
import '../library_repository.dart';
import '../metadata_reader.dart';
import '../models.dart';
import '../relative_path.dart';
import '../storage_root.dart';
import 'chunked_copy.dart';
import 'content_hash.dart';
import 'import_cancel_token.dart';
import 'import_file_system.dart';
import 'import_models.dart';

/// A source file that passed validation.
final class ImportSourceFile {
  const ImportSourceFile({
    required this.index,
    required this.path,
    required this.fileName,
    required this.format,
    required this.sizeBytes,
    this.contentHash,
  });

  /// Zero-based play order.
  final int index;

  /// Absolute source path.
  final String path;

  /// Base name of [path].
  final String fileName;

  /// Format from the extension.
  final AudioFormat format;

  /// Size at validation time.
  final int sizeBytes;

  /// Partial content hash, once the hashing stage has run.
  final String? contentHash;

  ImportSourceFile _withHash(String hash) => ImportSourceFile(
    index: index,
    path: path,
    fileName: fileName,
    format: format,
    sizeBytes: sizeBytes,
    contentHash: hash,
  );
}

/// What is about to be copied, handed to [ImportHooks.beforeCopy].
final class ImportPlan {
  const ImportPlan({
    required this.request,
    required this.bookId,
    required this.files,
    required this.contentHash,
  });

  /// The request being served.
  final ImportRequest request;

  /// Id the book will get.
  final String bookId;

  /// The validated, hashed sources in play order.
  final List<ImportSourceFile> files;

  /// Content hash of the whole book.
  final String contentHash;
}

/// Extra per-file validation (unsupported or corrupt detection, task 2.5).
/// Returns a failure to reject the file, or null to accept it.
typedef ImportFileCheck = FutureOr<ImportFailure?> Function(
  ImportSourceFile file,
);

/// Called after hashing, before anything is written (duplicate handling,
/// task 2.6). Returns a skip reason to stop with [ImportSkipped], or null
/// to go on.
typedef ImportPlanCheck = FutureOr<String?> Function(ImportPlan plan);

/// Called with the book about to be persisted; returns the book to persist
/// (supplied download metadata and covers, tasks 2.3 and 2.9). Throwing
/// fails the import with [ImportFailureKind.persistFailed] and cleans up.
typedef ImportBookDraftHook = FutureOr<NewBook> Function(
  NewBook draft,
  List<ImportedFile> files,
);

/// Points where later import tasks plug into the pipeline without changing
/// it.
final class ImportHooks {
  const ImportHooks({this.validateFile, this.beforeCopy, this.beforePersist});

  /// Runs for every source after the built-in checks pass.
  final ImportFileCheck? validateFile;

  /// Runs once after hashing.
  final ImportPlanCheck? beforeCopy;

  /// Runs once before persisting.
  final ImportBookDraftHook? beforePersist;
}

/// Names of the storage layout and the in-progress markers.
///
/// Layout (design decision 2): `<storage root>/Books/<book id>/<file name>`.
/// While an import runs, its book directory holds a marker file
/// [inProgressMarker] (created right after the directory, removed after the
/// book row is committed) and each file is copied to a temp name
/// `.golpo-import-<import id>-<index>.part` before it is renamed to its
/// final name. Anything carrying these names after a crash belongs to an
/// unfinished import; [ImportPipeline.cleanUpStaleImports] removes it.
abstract final class ImportLayout {
  /// Directory under the storage root that holds one directory per book.
  static const booksDirectory = 'Books';

  /// Marker file inside a book directory whose import has not finished.
  static const inProgressMarker = '.golpo-import-in-progress';

  /// Prefix of temp copies.
  static const tempPrefix = '.golpo-import-';

  /// Suffix of temp copies.
  static const tempSuffix = '.part';

  /// The temp name of file [index] of import [importId].
  static String tempName(String importId, int index) =>
      '$tempPrefix$importId-$index$tempSuffix';

  /// Whether [name] is a temp copy left by an import.
  static bool isTempName(String name) =>
      name.startsWith(tempPrefix) && name.endsWith(tempSuffix);

  /// The directory of book [bookId], relative to the storage root.
  static RelativePath bookDirectory(String bookId) =>
      RelativePath.parse('$booksDirectory/$bookId');
}

/// What [ImportPipeline.cleanUpStaleImports] did.
final class StaleImportReport {
  const StaleImportReport({
    required this.removedBookDirectories,
    required this.removedTempFiles,
    required this.completedBooks,
  });

  /// Book directories of imports that never reached the database, removed.
  final List<String> removedBookDirectories;

  /// Temp copies removed from directories of books that do exist.
  final List<String> removedTempFiles;

  /// Books whose row was committed but whose marker was still there; the
  /// marker was removed and the files kept.
  final List<String> completedBooks;
}

/// A running import.
final class ImportTask {
  ImportTask._(this.events, this.outcome);

  /// Progress, ending with one [ImportFinished]. A broadcast stream: listen
  /// right after [ImportPipeline.start] returns to see every event.
  final Stream<ImportEvent> events;

  /// Completes with the outcome (the same one [ImportFinished] carries).
  final Future<ImportOutcome> outcome;
}

/// Imports books into the library: validate, hash, copy, read metadata,
/// persist (design decision 3).
///
/// Guarantees:
/// - Nothing is written to the database before every file of the book is in
///   its final place, and the book is created in one transaction.
/// - Cancel, failure or a refused persist removes the book directory the
///   import created (with its temp and copied files) and leaves the database
///   untouched; there is never a book row without files or files without a
///   row, except across a crash, which [cleanUpStaleImports] repairs on the
///   next start.
/// - Cancelling after persistence has begun has no effect: the import
///   completes or rolls back on its own failure.
///
/// Bytes are moved by the [CopyEngine] (the isolate engine in the app), in
/// fixed chunks through one buffer, so memory does not grow with file size.
class ImportPipeline {
  ImportPipeline({
    required LibraryRepository repository,
    required MetadataReader metadataReader,
    required StorageRoot storageRoot,
    required ImportFileSystem fileSystem,
    required CopyEngine copyEngine,
    this.chunkSize = defaultCopyChunkSize,
    this.progressInterval = defaultProgressInterval,
    this.hooks = const ImportHooks(),
    IdGenerator? idGenerator,
  }) : _repo = repository,
       _reader = metadataReader,
       _resolver = StorageResolver(storageRoot),
       _fs = fileSystem,
       _engine = copyEngine,
       _newId = idGenerator ?? generateUuidV4;

  final LibraryRepository _repo;
  final MetadataReader _reader;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;
  final CopyEngine _engine;
  final IdGenerator _newId;

  /// Copy chunk size in bytes.
  final int chunkSize;

  /// Minimum time between two byte-progress events of one file.
  final Duration progressInterval;

  /// Extension points for later tasks.
  final ImportHooks hooks;

  final Set<String> _activeBookIds = {};

  /// Starts importing [request]. Cancel with [cancelToken]; sharing one
  /// token across several imports cancels the batch.
  ImportTask start(ImportRequest request, {ImportCancelToken? cancelToken}) {
    final events = StreamController<ImportEvent>.broadcast(sync: false);
    final outcome = Completer<ImportOutcome>();
    final run = _ImportRun(
      this,
      request,
      cancelToken ?? ImportCancelToken(),
      events,
    );
    // Start after the caller had a chance to listen.
    // The outcome completes after every event has been delivered.
    scheduleMicrotask(() async {
      try {
        final result = await run.execute();
        events.add(ImportFinished(result));
        await events.close();
        outcome.complete(result);
      } on Object catch (e, s) {
        await events.close();
        outcome.completeError(e, s);
      }
    });
    return ImportTask._(events.stream, outcome.future);
  }

  /// Imports [request] and returns the outcome (progress is not observed).
  Future<ImportOutcome> import(
    ImportRequest request, {
    ImportCancelToken? cancelToken,
  }) => start(request, cancelToken: cancelToken).outcome;

  /// Removes what crashed imports left behind. Call once on start, before
  /// any import runs (directories of imports running in this pipeline are
  /// skipped).
  ///
  /// A book directory with the in-progress marker is deleted when the
  /// library has no book with its id; when it has one, the crash happened
  /// after the commit, so only the marker and temp copies go. Stray temp
  /// copies in other book directories are deleted too.
  Future<StaleImportReport> cleanUpStaleImports() async {
    final removedDirs = <String>[];
    final removedTemps = <String>[];
    final completed = <String>[];
    final books = _resolver.resolve(
      RelativePath.parse(ImportLayout.booksDirectory),
    );
    for (final name in await _fs.list(books)) {
      if (_activeBookIds.contains(name)) continue;
      final dirRel = RelativePath.tryParse(
        '${ImportLayout.booksDirectory}/'
        '$name',
      );
      if (dirRel == null) continue;
      final dir = _resolver.resolve(dirRel);
      if ((await _fs.stat(dir))?.isFile ?? true) continue;
      final entries = await _fs.list(dir);
      if (entries.contains(ImportLayout.inProgressMarker)) {
        final committed = await _repo.getItem(name) is LibraryBook;
        if (!committed) {
          await _fs.delete(dir);
          removedDirs.add(dirRel.value);
          continue;
        }
        await _fs.delete(
          _resolver.resolve(dirRel.join(ImportLayout.inProgressMarker)),
        );
        completed.add(name);
      }
      for (final entry in entries) {
        if (ImportLayout.isTempName(entry)) {
          final temp = dirRel.join(entry);
          await _fs.delete(_resolver.resolve(temp));
          removedTemps.add(temp.value);
        }
      }
    }
    return StaleImportReport(
      removedBookDirectories: removedDirs,
      removedTempFiles: removedTemps,
      completedBooks: completed,
    );
  }
}

final class _Cancelled implements Exception {
  const _Cancelled(this.stage);
  final ImportStage stage;
}

final class _Failed implements Exception {
  _Failed(this.failures);
  _Failed.one(ImportFailure failure) : failures = [failure];
  final List<ImportFailure> failures;
}

final class _Skipped implements Exception {
  const _Skipped(this.reason);
  final String reason;
}

/// The state of one import from start to outcome.
final class _ImportRun {
  _ImportRun(this.p, this.request, this.token, this.events);

  final ImportPipeline p;
  final ImportRequest request;
  final ImportCancelToken token;
  final StreamController<ImportEvent> events;

  ImportStage stage = ImportStage.validating;
  int fileIndex = 0;
  int fileBytes = 0;
  int bytesDone = 0;
  List<ImportSourceFile> files = const [];
  String bookId = '';

  /// The book directory, once this import created it.
  String? createdDir;

  ImportFileSystem get fs => p._fs;

  Future<ImportOutcome> execute() async {
    final key = request.idempotencyKey;
    try {
      final result = await _steps();
      return result;
    } on _Cancelled catch (c) {
      await _cleanUp();
      return ImportCancelled(c.stage, idempotencyKey: key);
    } on _Failed catch (f) {
      await _cleanUp();
      return ImportFailed(List.unmodifiable(f.failures), idempotencyKey: key);
    } on _Skipped catch (s) {
      await _cleanUp();
      return ImportSkipped(s.reason, idempotencyKey: key);
    } on Object {
      await _cleanUp();
      rethrow;
    } finally {
      p._activeBookIds.remove(bookId);
    }
  }

  Future<ImportOutcome> _steps() async {
    _checkCancel();
    if (request.sourcePaths.isEmpty) {
      throw _Failed.one(
        const ImportFailure(
          kind: ImportFailureKind.invalidRequest,
          message: 'The import has no files.',
        ),
      );
    }
    bookId = request.bookId ?? p._newId();
    if (!_isPlainSegment(bookId)) {
      throw _Failed.one(
        ImportFailure(
          kind: ImportFailureKind.invalidRequest,
          message: 'The book id "$bookId" cannot name a directory.',
        ),
      );
    }
    if (!p._activeBookIds.add(bookId)) {
      bookId = '';
      throw _Failed.one(
        ImportFailure(
          kind: ImportFailureKind.destinationCollision,
          message: 'Book ${request.bookId} is already being imported.',
        ),
      );
    }

    await _validate();
    await _hash();
    final relPaths = await _copy();
    final imported = await _readMetadata(relPaths);
    final book = await _persist(imported);
    return ImportSucceeded(
      book: book,
      files: List.unmodifiable(imported),
      idempotencyKey: request.idempotencyKey,
    );
  }

  // ---- validate -----------------------------------------------------------

  Future<void> _validate() async {
    _enter(ImportStage.validating);
    final failures = <ImportFailure>[];
    final valid = <ImportSourceFile>[];
    for (var i = 0; i < request.sourcePaths.length; i++) {
      _checkCancel();
      final path = request.sourcePaths[i];
      final name = _baseName(path);
      fileIndex = i;
      _emit(name);
      final format = AudioFormat.fromExtension(name);
      if (format == null || !name.contains('.')) {
        failures.add(
          _fail(
            ImportFailureKind.unsupportedFormat,
            path,
            'The format of "$name" is not supported.',
          ),
        );
        continue;
      }
      final ImportEntryInfo? info;
      try {
        info = await fs.stat(path);
      } on ImportIoException catch (e) {
        failures.add(_fromIo(e, path, reading: true));
        continue;
      }
      if (info == null) {
        failures.add(
          _fail(
            ImportFailureKind.sourceMissing,
            path,
            '"$name" does not exist.',
          ),
        );
        continue;
      }
      if (!info.isFile) {
        failures.add(
          _fail(
            ImportFailureKind.sourceUnreadable,
            path,
            '"$name" is not a file.',
          ),
        );
        continue;
      }
      try {
        await (await fs.openRead(path)).close();
      } on ImportIoException catch (e) {
        failures.add(_fromIo(e, path, reading: true));
        continue;
      }
      final file = ImportSourceFile(
        index: i,
        path: path,
        fileName: name,
        format: format,
        sizeBytes: info.sizeBytes,
      );
      final extra = await p.hooks.validateFile?.call(file);
      if (extra != null) {
        failures.add(extra);
        continue;
      }
      valid.add(file);
    }
    if (failures.isNotEmpty) throw _Failed(failures);
    files = valid;

    // The destination must be free, in the database and on disk.
    if (await p._repo.getItem(bookId) != null) {
      throw _Failed.one(
        ImportFailure(
          kind: ImportFailureKind.destinationCollision,
          message: 'The library already has an item with id $bookId.',
        ),
      );
    }
    final dir = p._resolver.resolve(ImportLayout.bookDirectory(bookId));
    if (await _io(() => fs.stat(dir), null) != null) {
      throw _Failed.one(
        ImportFailure(
          kind: ImportFailureKind.destinationCollision,
          message:
              'The book directory ${ImportLayout.bookDirectory(bookId)} '
              'already exists.',
        ),
      );
    }
  }

  // ---- hash ---------------------------------------------------------------

  Future<void> _hash() async {
    _enter(ImportStage.hashing);
    final hashed = <ImportSourceFile>[];
    for (final file in files) {
      _checkCancel();
      fileIndex = file.index;
      _emit(file.fileName);
      try {
        hashed.add(
          file._withHash(
            await partialContentHash(fs, file.path, file.sizeBytes),
          ),
        );
      } on ImportIoException catch (e) {
        throw _Failed.one(_fromIo(e, file.path, reading: true));
      }
    }
    files = hashed;
    final reason = await p.hooks.beforeCopy?.call(
      ImportPlan(
        request: request,
        bookId: bookId,
        files: List.unmodifiable(files),
        contentHash: bookContentHash([for (final f in files) f.contentHash!]),
      ),
    );
    if (reason != null) throw _Skipped(reason);
  }

  // ---- copy ---------------------------------------------------------------

  Future<List<(RelativePath, CopyStats)>> _copy() async {
    _checkCancel();
    _enter(ImportStage.copying);
    final dirRel = ImportLayout.bookDirectory(bookId);
    final books = p._resolver.resolve(
      RelativePath.parse(ImportLayout.booksDirectory),
    );
    final dir = p._resolver.resolve(dirRel);
    await _io(() => fs.createDirectory(books, recursive: true), null);
    final root = await _io(() => fs.resolveLinks(p._resolver.root.path), null);
    final realBooks = await _io(() => fs.resolveLinks(books), null);
    if (!realBooks.startsWith('$root/') && !realBooks.startsWith('$root\\')) {
      throw _Failed.one(
        const ImportFailure(
          kind: ImportFailureKind.writeFailed,
          message: 'The books directory leads outside the storage root.',
        ),
      );
    }
    try {
      await fs.createDirectory(dir);
    } on ImportIoException catch (e) {
      throw _Failed.one(_fromIo(e, null, reading: false));
    }
    createdDir = dir;
    final marker = await _io(
      () => fs.createWrite(
        p._resolver.resolve(dirRel.join(ImportLayout.inProgressMarker)),
      ),
      null,
    );
    await _io(marker.close, null);

    final importId = p._newId();
    final taken = <String>{};
    final result = <(RelativePath, CopyStats)>[];
    for (final file in files) {
      _checkCancel();
      fileIndex = file.index;
      fileBytes = 0;
      _emit(file.fileName);
      final name = _uniqueName(_destinationName(file), taken);
      final finalRel = dirRel.join(name);
      final tempAbs = p._resolver.resolve(
        dirRel.join(ImportLayout.tempName(importId, file.index)),
      );
      final copied = await p._engine.copy(
        CopyJob(
          source: file.path,
          destination: tempAbs,
          expectedBytes: file.sizeBytes,
          chunkSize: p.chunkSize,
          progressInterval: p.progressInterval,
        ),
        cancelToken: token,
        onProgress: (bytes) {
          fileBytes = bytes;
          _emit(file.fileName, bytesOverride: bytesDone + bytes);
        },
      );
      switch (copied) {
        case CopyCancelled():
          throw const _Cancelled(ImportStage.copying);
        case CopyFailed(:final error, :final duringRead, :final sourceChanged):
          throw _Failed.one(
            sourceChanged
                ? _fail(
                    ImportFailureKind.sourceChanged,
                    file.path,
                    error.message,
                  )
                : _fromIo(error, file.path, reading: duringRead),
          );
        case CopyCompleted(:final stats):
          final finalAbs = p._resolver.resolve(finalRel);
          if (await _io(() => fs.stat(finalAbs), file.path) != null) {
            throw _Failed.one(
              _fail(
                ImportFailureKind.destinationCollision,
                file.path,
                '$finalRel already exists.',
              ),
            );
          }
          try {
            await fs.rename(tempAbs, finalAbs);
          } on ImportIoException catch (e) {
            throw _Failed.one(_fromIo(e, file.path, reading: false));
          }
          bytesDone += file.sizeBytes;
          fileBytes = file.sizeBytes;
          _emit(file.fileName);
          result.add((finalRel, stats));
      }
    }
    return result;
  }

  // ---- metadata -----------------------------------------------------------

  Future<List<ImportedFile>> _readMetadata(
    List<(RelativePath, CopyStats)> copied,
  ) async {
    _enter(ImportStage.readingMetadata);
    final failures = <ImportFailure>[];
    final imported = <ImportedFile>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      _checkCancel();
      fileIndex = file.index;
      _emit(file.fileName);
      final (rel, stats) = copied[i];
      try {
        final metadata = await p._reader.read(p._resolver.resolve(rel));
        imported.add(
          ImportedFile(
            sourcePath: file.path,
            relativePath: rel.value,
            contentHash: file.contentHash!,
            metadata: metadata,
            copy: stats,
          ),
        );
      } on MetadataReadException catch (e) {
        failures.add(
          ImportFailure(
            kind: ImportFailureKind.metadataUnreadable,
            message: e.message,
            sourcePath: file.path,
            metadataErrorKind: e.kind,
          ),
        );
      }
    }
    if (failures.isNotEmpty) throw _Failed(failures);
    return imported;
  }

  // ---- persist ------------------------------------------------------------

  Future<LibraryBook> _persist(List<ImportedFile> imported) async {
    _checkCancel();
    // From here on the import is not cancellable.
    _enter(ImportStage.persisting);
    bytesDone = _bytesTotal;
    _emit(files.first.fileName);
    final dirRel = ImportLayout.bookDirectory(bookId);
    var offset = 0;
    final chapters = <NewBookChapter>[];
    for (final f in imported) {
      for (final c in f.metadata.chapters) {
        chapters.add(
          NewBookChapter(
            title: c.title,
            startMs: offset + c.start.inMilliseconds,
            endMs: offset + c.end.inMilliseconds,
          ),
        );
      }
      offset += f.metadata.duration.inMilliseconds;
    }
    var draft = NewBook(
      id: bookId,
      title: _title(imported),
      parentId: request.parentId,
      author: _firstNonEmpty([for (final f in imported) f.metadata.author]),
      sourceId: request.sourceId,
      sourceUrl: request.sourceUrl,
      contentHash: bookContentHash([for (final f in imported) f.contentHash]),
      files: [
        for (final f in imported)
          NewBookFile(
            relativePath: f.relativePath.substring(dirRel.value.length + 1),
            durationMs: f.metadata.duration.inMilliseconds,
            sizeBytes: f.copy.bytes,
          ),
      ],
      chapters: chapters,
    );
    LibraryBook book;
    try {
      final hook = p.hooks.beforePersist;
      if (hook != null) draft = await hook(draft, imported);
      if (draft.id != bookId) {
        throw StateError('beforePersist must keep the book id.');
      }
      book = await p._repo.createBook(draft);
    } on Object catch (e) {
      // The transaction rolled back, unless the commit went through and the
      // error came after it: then the book exists and keeps its files.
      final existing = await _committedBook();
      if (existing == null) {
        throw _Failed.one(
          ImportFailure(
            kind:
                e is LibraryException && e.kind == LibraryErrorKind.duplicateId
                ? ImportFailureKind.destinationCollision
                : ImportFailureKind.persistFailed,
            message: '$e',
          ),
        );
      }
      book = existing;
    }
    // Committed: the files belong to the book now.
    final dir = createdDir;
    createdDir = null;
    if (dir != null) {
      try {
        await fs.delete(
          p._resolver.resolve(dirRel.join(ImportLayout.inProgressMarker)),
        );
      } on ImportIoException {
        // A leftover marker of a committed book is cleared on next start.
      }
    }
    return book;
  }

  Future<LibraryBook?> _committedBook() async {
    try {
      final item = await p._repo.getItem(bookId);
      return item is LibraryBook ? item : null;
    } on Object {
      return null;
    }
  }

  String _title(List<ImportedFile> imported) {
    final first = imported.first;
    final stem = _stem(_baseName(first.sourcePath));
    final candidates = imported.length == 1
        ? [first.metadata.title, request.title, stem]
        : [first.metadata.album, request.title, stem];
    return _firstNonEmpty(candidates) ?? 'Untitled';
  }

  // ---- helpers ------------------------------------------------------------

  Future<void> _cleanUp() async {
    final dir = createdDir;
    if (dir == null) return;
    createdDir = null;
    try {
      await fs.delete(dir);
    } on ImportIoException {
      // The marker stays behind, so cleanUpStaleImports removes it later.
    }
  }

  void _checkCancel() {
    if (token.isCancelled) throw _Cancelled(stage);
  }

  void _enter(ImportStage next) {
    stage = next;
    fileIndex = 0;
    fileBytes = 0;
  }

  int get _bytesTotal {
    var total = 0;
    for (final f in files) {
      total += f.sizeBytes;
    }
    return total;
  }

  void _emit(String fileName, {int? bytesOverride}) {
    if (events.isClosed) return;
    var total = 0;
    for (final f in files) {
      if (f.index == fileIndex) total = f.sizeBytes;
    }
    events.add(
      ImportProgress(
        stage: stage,
        fileIndex: fileIndex,
        fileCount: request.sourcePaths.length,
        fileName: fileName,
        fileBytesCopied: fileBytes,
        fileBytesTotal: total,
        bytesCopied: bytesOverride ?? bytesDone,
        bytesTotal: _bytesTotal,
      ),
    );
  }

  Future<T> _io<T>(Future<T> Function() action, String? path) async {
    try {
      return await action();
    } on ImportIoException catch (e) {
      throw _Failed.one(_fromIo(e, path, reading: false));
    }
  }

  ImportFailure _fail(ImportFailureKind kind, String? path, String message) =>
      ImportFailure(kind: kind, message: message, sourcePath: path);

  ImportFailure _fromIo(
    ImportIoException e,
    String? path, {
    required bool reading,
  }) {
    final kind = switch (e.kind) {
      ImportIoErrorKind.storageFull => ImportFailureKind.storageFull,
      ImportIoErrorKind.notFound when reading =>
        ImportFailureKind.sourceMissing,
      _ when reading => ImportFailureKind.sourceUnreadable,
      ImportIoErrorKind.alreadyExists => ImportFailureKind.destinationCollision,
      _ => ImportFailureKind.writeFailed,
    };
    return _fail(kind, path, e.message);
  }

  /// The file name for [file] inside the book directory: the source's base
  /// name made safe as one path segment.
  String _destinationName(ImportSourceFile file) {
    final buf = StringBuffer();
    for (final rune in file.fileName.runes) {
      buf.write(rune < 0x20 || rune == 0x7F ? '_' : String.fromCharCode(rune));
    }
    var name = buf.toString().trim();
    final ext = '.${file.format.name}';
    if (name.startsWith('.')) name = '_$name';
    if (name == ext || name.isEmpty) name = 'part-${file.index + 1}$ext';
    const max = RelativePath.maxSegmentLength - 8;
    if (name.length > max) {
      name = '${name.substring(0, max - ext.length)}$ext';
    }
    return name;
  }

  /// [name], or `name (2).ext` and so on when a sibling already has it
  /// (case-insensitively, as on APFS and NTFS).
  String _uniqueName(String name, Set<String> taken) {
    var candidate = name;
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var n = 2; taken.contains(candidate.toLowerCase()); n++) {
      candidate = '$stem ($n)$ext';
    }
    taken.add(candidate.toLowerCase());
    return candidate;
  }
}

bool _isPlainSegment(String id) {
  final rel = RelativePath.tryParse(id);
  return rel != null &&
      rel.segments.length == 1 &&
      !id.startsWith('.') &&
      !id.contains(r'\');
}

String _baseName(String path) {
  final i = path.lastIndexOf(RegExp(r'[/\\]'));
  return i < 0 ? path : path.substring(i + 1);
}

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String? _firstNonEmpty(Iterable<String?> values) {
  for (final v in values) {
    final t = v?.trim();
    if (t != null && t.isNotEmpty) return t;
  }
  return null;
}
