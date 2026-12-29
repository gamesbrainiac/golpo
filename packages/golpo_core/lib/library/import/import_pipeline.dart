/// The import pipeline core: validate, hash, copy, read metadata, persist.
library;

import 'dart:async';
import 'dart:typed_data';

import '../book_metadata.dart';
import '../cover_reencoder.dart';
import '../drift_library_repository.dart' show IdGenerator, generateUuidV4;
import '../file_details.dart';
import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/grant_budget.dart';
import '../linked/grant_releaser.dart';
import '../linked/linked_document_reader.dart';
import '../metadata_reader.dart';
import '../models.dart';
import '../relative_path.dart';
import '../storage_root.dart';
import 'chunked_copy.dart';
import 'content_hash.dart';
import 'import_cancel_token.dart';
import 'import_duplicates.dart';
import 'import_file_system.dart';
import 'import_models.dart';
import 'import_rejection.dart' show headerMatchesFormat;

/// A source file that passed validation.
final class ImportSourceFile {
  const ImportSourceFile({
    required this.index,
    required this.path,
    required this.fileName,
    required this.format,
    required this.sizeBytes,
    this.contentHash,
    this.link,
    this.modifiedAtMs,
    this.copyFromDocument = false,
  });

  /// Zero-based play order.
  final int index;

  /// Absolute source path, or the linked document's URI.
  final String path;

  /// Base name of [path], or the linked document's display name.
  final String fileName;

  /// Format from the extension (of the display name, for a linked file).
  final AudioFormat format;

  /// The document this file is linked to, or null for a file to copy.
  final LinkedSource? link;

  /// Last-modified time of a linked document (epoch milliseconds), if known.
  final int? modifiedAtMs;

  /// A linked document that cannot be read in place (a pipe or a virtual
  /// document): it is copied once from the provider's stream (Q2).
  final bool copyFromDocument;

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
    link: link,
    modifiedAtMs: modifiedAtMs,
    copyFromDocument: copyFromDocument,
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
/// Returns a failure to reject the file, or null to accept it. Runs for
/// files to copy only: a linked file has no path to read, so the pipeline
/// checks its size and header itself and its metadata in the metadata stage.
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

  /// Directory under the storage root that holds the cached covers, one
  /// `<book id>.jpg` per book (design decision 4).
  static const coversDirectory = 'Covers';

  /// The cover of book [bookId], relative to the storage root.
  static RelativePath coverPath(String bookId) =>
      RelativePath.parse('$coversDirectory/$bookId.jpg');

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
    this.removedOrphanFiles = const [],
  });

  /// Book directories of imports that never reached the database, removed.
  final List<String> removedBookDirectories;

  /// Temp copies removed from directories of books that do exist.
  final List<String> removedTempFiles;

  /// Books whose row was committed but whose marker was still there; the
  /// marker was removed and the files kept.
  final List<String> completedBooks;

  /// Audio files no book row refers to, removed from the directory of a book
  /// whose replace was interrupted (the new files of a replace that never
  /// committed, or the old files of one that did).
  final List<String> removedOrphanFiles;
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
    this.duplicateResolver,
    int fullHashChunkSize = 1024 * 1024,
    IdGenerator? idGenerator,
    DocumentAccess? documentAccess,
    LinkedDocumentReader? linkedReader,
  }) : _repo = repository,
       _detector = DuplicateDetector(
         repository: repository,
         storageRoot: storageRoot,
         fileSystem: fileSystem,
         fullHashChunkSize: fullHashChunkSize,
         documentAccess: documentAccess,
         linkedReader: linkedReader,
       ),
       _access = documentAccess,
       _linkedReader = linkedReader,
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
  final DuplicateDetector _detector;
  final DocumentAccess? _access;
  final LinkedDocumentReader? _linkedReader;

  /// Asked what to do with a duplicate. Duplicate detection is on only when
  /// a resolver is given here or to [start]; without one every import adds
  /// a book.
  final DuplicateResolver? duplicateResolver;

  /// Copy chunk size in bytes.
  final int chunkSize;

  /// Minimum time between two byte-progress events of one file.
  final Duration progressInterval;

  /// Extension points for later tasks.
  final ImportHooks hooks;

  final Set<String> _activeBookIds = {};

  /// Whether any import has been planned or started on this pipeline; the
  /// start-up grant release must run before that (see [releaseOrphanGrants]).
  bool _importsBegan = false;

  /// Starts importing [request]. Cancel with [cancelToken]; sharing one
  /// token across several imports cancels the batch. [duplicateResolver]
  /// overrides the pipeline's own for this import.
  ImportTask start(
    ImportRequest request, {
    ImportCancelToken? cancelToken,
    DuplicateResolver? duplicateResolver,
  }) {
    _importsBegan = true;
    final events = StreamController<ImportEvent>.broadcast(sync: false);
    final outcome = Completer<ImportOutcome>();
    final run = _ImportRun(
      this,
      request,
      cancelToken ?? ImportCancelToken(),
      events,
      duplicateResolver ?? this.duplicateResolver,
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
    DuplicateResolver? duplicateResolver,
  }) => start(
    request,
    cancelToken: cancelToken,
    duplicateResolver: duplicateResolver,
  ).outcome;

  /// Releases the document grants of [request]'s linked sources that no
  /// book part refers to (design L2: a grant taken for a document that did not become
  /// a book must not count against the platform's limit). The import
  /// pipeline does this itself for a cancelled, failed or skipped import;
  /// call it for a request that was never started (the rest of a cancelled
  /// batch). Release failures are ignored: an unused grant only costs a
  /// slot, and a later sweep releases it.
  Future<void> releaseUnusedGrants(ImportRequest request) async {
    final access = _access;
    if (access == null || !request.isLinked) return;
    final Set<String> referenced;
    try {
      referenced = await _repo.referencedGrantUris();
    } on Object {
      // Without knowing which grants books use, releasing could cut a book
      // off its file; keeping one unused grant is the safe side.
      return;
    }
    // Only a document's own grant: a tree grant covers the other books of
    // its folder too, so the folder importer decides about it (design L8).
    final grants = {
      for (final l in request.linkedSources)
        if (!l.copyOnce && l.grantUri == l.documentUri) l.grantUri,
    };
    for (final grant in grants.difference(referenced)) {
      try {
        await access.releaseGrant(grant);
      } on Object {
        // Left for the start-up sweep (task 2.26).
      }
    }
  }

  /// The document grants among [requests]' linked single files that must be
  /// refused so Golpo stays within `limit - 16` grants (design L2, owner
  /// answer Q1). The picker already took a grant for each picked document, so
  /// the system's grants are counted without them and the first picks that
  /// fit keep theirs; grants of books are never refused. Empty when unknown
  /// (no access, or the library cannot be read): the platform then decides.
  Future<Set<String>> grantsOverLimit(
    List<ImportRequest> requests,
    int limit, {
    int headroom = grantHeadroom,
  }) async {
    _importsBegan = true;
    final access = _access;
    if (access == null) return const {};
    final candidates = [
      for (final r in requests)
        if (r.isLinked)
          for (final l in r.linkedSources)
            if (!l.copyOnce && l.grantUri == l.documentUri) l.grantUri,
    ];
    if (candidates.isEmpty) return const {};
    try {
      return grantsOverBudget(
        candidates: candidates,
        held: {for (final g in await access.persistedGrants()) g.uri},
        referenced: await _repo.referencedGrantUris(),
        limit: limit,
        headroom: headroom,
      );
    } on Object {
      return const {};
    }
  }

  /// Releases every persisted grant no book part refers to (design L2: the
  /// count must not leak). Call once at start-up, before any import is
  /// planned or started: a grant an import in progress has just taken is not
  /// referenced yet, so this does nothing (returns false) once one began.
  /// Grants in [keep] (the Android watched folder's tree, which no book part
  /// refers to) are never released.
  Future<bool> releaseOrphanGrants({Set<String> keep = const {}}) async {
    final access = _access;
    if (access == null || _importsBegan || _activeBookIds.isNotEmpty) {
      return false;
    }
    try {
      final held = {for (final g in await access.persistedGrants()) g.uri};
      final referenced = await _repo.referencedGrantUris();
      // An import may have been planned while the grants were read.
      if (_importsBegan) return false;
      await GrantReleaser(
        _repo,
        access,
      ).releaseUnused(held.difference(referenced).difference(keep));
      return true;
    } on Object {
      return false;
    }
  }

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
    final removedOrphans = <String>[];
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
        final details = await _repo.getBook(name);
        if (details == null) {
          await _fs.delete(dir);
          // The cover is written just before the commit, marker present.
          await _fs.delete(_resolver.resolve(ImportLayout.coverPath(name)));
          removedDirs.add(dirRel.value);
          continue;
        }
        // The book exists: either the crash came after its first commit, or
        // a replace was interrupted. Remove what the row does not refer to
        // (temp copies, and audio files of the losing side of a replace)
        // first, the marker last, so a crash here is repaired next start.
        final referenced = {
          for (final f in details.files)
            f.relativePath.split('/').first.toLowerCase(),
        };
        for (final entry in entries) {
          if (entry == ImportLayout.inProgressMarker) continue;
          final rel = dirRel.join(entry);
          if (ImportLayout.isTempName(entry)) {
            await _fs.delete(_resolver.resolve(rel));
            removedTemps.add(rel.value);
          } else if (details.files.isNotEmpty &&
              AudioFormat.fromExtension(entry) != null &&
              !referenced.contains(entry.toLowerCase())) {
            await _fs.delete(_resolver.resolve(rel));
            removedOrphans.add(rel.value);
          }
        }
        await _fs.delete(
          _resolver.resolve(dirRel.join(ImportLayout.inProgressMarker)),
        );
        completed.add(name);
        continue;
      }
      for (final entry in entries) {
        if (ImportLayout.isTempName(entry)) {
          final temp = dirRel.join(entry);
          await _fs.delete(_resolver.resolve(temp));
          removedTemps.add(temp.value);
        }
      }
    }
    final covers = _resolver.resolve(
      RelativePath.parse(ImportLayout.coversDirectory),
    );
    for (final name in await _fs.list(covers)) {
      if (!ImportLayout.isTempName(name)) continue;
      final rel = RelativePath.parse('${ImportLayout.coversDirectory}/$name');
      await _fs.delete(_resolver.resolve(rel));
      removedTemps.add(rel.value);
    }
    return StaleImportReport(
      removedBookDirectories: removedDirs,
      removedTempFiles: removedTemps,
      completedBooks: completed,
      removedOrphanFiles: removedOrphans,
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
  const _Skipped(this.reason, [this.duplicateOf]);
  final String reason;
  final LibraryBook? duplicateOf;
}

/// The state of one import from start to outcome.
final class _ImportRun {
  _ImportRun(this.p, this.request, this.token, this.events, this.resolver);

  final ImportPipeline p;
  final ImportRequest request;
  final ImportCancelToken token;
  final StreamController<ImportEvent> events;
  final DuplicateResolver? resolver;

  ImportStage stage = ImportStage.validating;
  int fileIndex = 0;
  int fileBytes = 0;
  int bytesDone = 0;
  List<ImportSourceFile> files = const [];
  String bookId = '';

  /// The book directory, once this import created it.
  String? createdDir;

  /// Display names of the documents copied because they cannot be read in
  /// place.
  List<String> copiedFromDocuments = const [];

  /// Absolute paths of the cover (temp copy, then final file) this import
  /// wrote; removed again on any failure before the commit.
  final List<String> coverCreated = [];

  /// The existing book whose files this import replaces ("replace" chosen).
  DuplicateMatch? replacing;

  /// The existing book this one is kept next to ("keep both" chosen).
  LibraryBook? keptBoth;

  /// Absolute paths a replace created inside the existing book directory
  /// (marker, temp copies, renamed new files); removed again on any failure
  /// before the commit. The old files are never in this list.
  final List<String> replaceCreated = [];

  ImportFileSystem get fs => p._fs;

  Future<ImportOutcome> execute() async {
    final key = request.idempotencyKey;
    try {
      final result = await _steps();
      // The copy needs no grant any more (Q2): give it back.
      if (copiedFromDocuments.isNotEmpty) await p.releaseUnusedGrants(request);
      return result;
    } on _Cancelled catch (c) {
      await _cleanUp();
      await p.releaseUnusedGrants(request);
      return ImportCancelled(c.stage, idempotencyKey: key);
    } on _Failed catch (f) {
      await _cleanUp();
      await p.releaseUnusedGrants(request);
      return ImportFailed(List.unmodifiable(f.failures), idempotencyKey: key);
    } on _Skipped catch (s) {
      await _cleanUp();
      await p.releaseUnusedGrants(request);
      return ImportSkipped(
        s.reason,
        duplicateOf: s.duplicateOf,
        idempotencyKey: key,
      );
    } on Object {
      await _cleanUp();
      await p.releaseUnusedGrants(request);
      rethrow;
    } finally {
      p._activeBookIds.remove(bookId);
      final r = replacing;
      if (r != null) p._activeBookIds.remove(r.book.id);
    }
  }

  Future<ImportOutcome> _steps() async {
    _checkCancel();
    if (request.sourceCount == 0) {
      throw _Failed.one(
        const ImportFailure(
          kind: ImportFailureKind.invalidRequest,
          message: 'The import has no files.',
        ),
      );
    }
    if (request.isLinked &&
        (request.sourcePaths.isNotEmpty ||
            p._access == null ||
            p._linkedReader == null)) {
      throw _Failed.one(
        ImportFailure(
          kind: ImportFailureKind.invalidRequest,
          message: request.sourcePaths.isNotEmpty
              ? 'An import links documents or copies files, not both.'
              : 'This pipeline cannot read linked documents.',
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

    if (request.isLinked) {
      await _validateLinked();
    } else {
      await _validate();
    }
    // A document that cannot be read in place makes the whole book a copied
    // one: its files are copied now (so they can be hashed) and the rest is
    // the ordinary copied-book path.
    var streamedCopies = files.any((f) => f.copyFromDocument)
        ? await _copyFromDocuments()
        : null;
    await _hash();
    // "Replace" chosen for such a document: its copies move from the new
    // directory into the replaced book's own.
    if (streamedCopies != null && replacing != null) {
      streamedCopies = await _moveIntoReplaced(streamedCopies);
    }
    // A linked import has no copy stage (design L10): the documents are read
    // in place and nothing is written to the storage but the cover.
    final imported = streamedCopies != null
        ? await _readMetadata(streamedCopies)
        : request.isLinked
        ? await _readLinkedMetadata()
        : await _readMetadata(await _copy());
    final target = replacing;
    if (target != null) {
      final book = await _persistReplace(target, imported);
      return ImportReplaced(
        book: book,
        files: List.unmodifiable(imported),
        idempotencyKey: request.idempotencyKey,
      );
    }
    final book = await _persist(imported);
    return ImportSucceeded(
      book: book,
      files: List.unmodifiable(imported),
      keptBothWith: keptBoth,
      copiedFromDocuments: copiedFromDocuments,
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

  /// Validates linked documents by display name (format), `stat` (still
  /// granted, still there, size) and an `open` (seekable) with a header
  /// check through the descriptor. Nothing is copied.
  Future<void> _validateLinked() async {
    _enter(ImportStage.validating);
    final access = p._access!;
    final failures = <ImportFailure>[];
    final valid = <ImportSourceFile>[];
    for (var i = 0; i < request.linkedSources.length; i++) {
      _checkCancel();
      final source = request.linkedSources[i];
      final uri = source.documentUri;
      final name = source.displayName;
      fileIndex = i;
      _emit(name);
      final format = AudioFormat.fromExtension(name);
      if (format == null || !name.contains('.')) {
        failures.add(
          _fail(
            ImportFailureKind.unsupportedFormat,
            uri,
            'The format of "$name" is not supported.',
          ),
        );
        continue;
      }
      final DocumentStat stat;
      try {
        stat = (await access.stat([uri])).single;
      } on DocumentException catch (e) {
        failures.add(_fromDocument(e.kind, uri, name));
        continue;
      }
      final error = stat.error;
      if (error != null) {
        failures.add(_fromDocument(error, uri, name));
        continue;
      }
      if (source.copyOnce) {
        // Shared or opened with Golpo: never linked. Copied once from the
        // provider's stream; the header is checked on the copy.
        valid.add(
          ImportSourceFile(
            index: i,
            path: uri,
            fileName: name,
            format: format,
            sizeBytes: stat.sizeBytes ?? 0,
            link: source,
            modifiedAtMs: stat.lastModifiedMs ?? source.modifiedAtMs,
            copyFromDocument: true,
          ),
        );
        continue;
      }
      final (ImportFailure?, int) checked;
      try {
        checked = await _withDocument(uri, (doc) async {
          if (doc.sizeBytes == 0) {
            return (
              _fail(ImportFailureKind.emptyFile, uri, '"$name" is empty.'),
              0,
            );
          }
          final head = await _readHead(uri, doc);
          if (!headerMatchesFormat(format, head)) {
            return (
              _fail(
                ImportFailureKind.contentMismatch,
                uri,
                '"$name" is not a ${format.name} file.',
              ),
              doc.sizeBytes,
            );
          }
          return (null, doc.sizeBytes);
        });
      } on DocumentException catch (e) {
        if (e.kind == DocumentErrorKind.notSeekable) {
          // Not readable in place: copied once from its stream (Q2). The
          // header is checked on the copy, so the document is read once.
          valid.add(
            ImportSourceFile(
              index: i,
              path: uri,
              fileName: name,
              format: format,
              sizeBytes: stat.sizeBytes ?? 0,
              link: source,
              modifiedAtMs: stat.lastModifiedMs ?? source.modifiedAtMs,
              copyFromDocument: true,
            ),
          );
          continue;
        }
        failures.add(_fromDocument(e.kind, uri, name));
        continue;
      } on ImportIoException catch (e) {
        failures.add(_fromIo(e, uri, reading: true));
        continue;
      }
      final (problem, size) = checked;
      if (problem != null) {
        failures.add(problem);
        continue;
      }
      valid.add(
        ImportSourceFile(
          index: i,
          path: uri,
          fileName: name,
          format: format,
          sizeBytes: size,
          link: source,
          modifiedAtMs: stat.lastModifiedMs ?? source.modifiedAtMs,
        ),
      );
    }
    if (failures.isNotEmpty) throw _Failed(failures);
    files = valid;
    if (await p._repo.getItem(bookId) != null) {
      throw _Failed.one(
        ImportFailure(
          kind: ImportFailureKind.destinationCollision,
          message: 'The library already has an item with id $bookId.',
        ),
      );
    }
  }

  /// Opens [uri], runs [action] on the descriptor and closes it again,
  /// whatever happens (design L3: every handle is given back).
  Future<T> _withDocument<T>(
    String uri,
    Future<T> Function(OpenedDocument doc) action,
  ) async {
    final access = p._access!;
    final doc = await access.open(uri);
    try {
      return await action(doc);
    } finally {
      await access.close(doc.handle);
    }
  }

  /// Up to [_headBytes] from the start of the open document [uri].
  Future<Uint8List> _readHead(String uri, OpenedDocument doc) async {
    final reader = p._linkedReader!.chunks(uri, doc);
    try {
      final buffer = Uint8List(_headBytes);
      var filled = 0;
      while (filled < _headBytes) {
        final view = Uint8List.sublistView(buffer, filled);
        final n = await reader.readInto(view, view.length);
        if (n <= 0) break;
        filled += n;
      }
      return Uint8List.sublistView(buffer, 0, filled);
    } finally {
      await reader.close();
    }
  }

  static const _headBytes = 4096;

  ImportFailure _fromDocument(
    DocumentErrorKind kind,
    String uri,
    String name,
  ) => switch (kind) {
    DocumentErrorKind.notFound => _fail(
      ImportFailureKind.sourceMissing,
      uri,
      '"$name" no longer exists.',
    ),
    DocumentErrorKind.revoked => _fail(
      ImportFailureKind.sourceUnreadable,
      uri,
      'Golpo could not keep access to "$name".',
    ),
    DocumentErrorKind.notDownloaded => _fail(
      ImportFailureKind.sourceNotDownloaded,
      uri,
      '"$name" is not downloaded to this device.',
    ),
    // Only reached when the stream itself reports it (the in-place check
    // copies such a document instead, owner answer Q2).
    DocumentErrorKind.notSeekable => _fail(
      ImportFailureKind.sourceUnreadable,
      uri,
      '"$name" is not stored on this device and cannot be read in place.',
    ),
    DocumentErrorKind.other || DocumentErrorKind.limitExceeded => _fail(
      ImportFailureKind.sourceUnreadable,
      uri,
      '"$name" cannot be read.',
    ),
  };

  // ---- hash ---------------------------------------------------------------

  Future<void> _hash() async {
    _enter(ImportStage.hashing);
    final hashed = <ImportSourceFile>[];
    for (final file in files) {
      _checkCancel();
      fileIndex = file.index;
      _emit(file.fileName);
      try {
        final String hash;
        if (file.link != null) {
          hash = await _withDocument(file.path, (doc) async {
            final reader = p._linkedReader!.chunks(file.path, doc);
            try {
              return await partialContentHashOf(reader, file.sizeBytes);
            } finally {
              await reader.close();
            }
          });
        } else {
          hash = await partialContentHash(fs, file.path, file.sizeBytes);
        }
        hashed.add(file._withHash(hash));
      } on ImportIoException catch (e) {
        throw _Failed.one(_fromIo(e, file.path, reading: true));
      } on DocumentException catch (e) {
        throw _Failed.one(_fromDocument(e.kind, file.path, file.fileName));
      }
    }
    files = hashed;
    final plan = ImportPlan(
      request: request,
      bookId: bookId,
      files: List.unmodifiable(files),
      contentHash: bookContentHash([for (final f in files) f.contentHash!]),
    );
    final reason = await p.hooks.beforeCopy?.call(plan);
    if (reason != null) throw _Skipped(reason);
    await _resolveDuplicate(plan);
  }

  /// Detects a duplicate of [plan] and applies the resolver's decision.
  Future<void> _resolveDuplicate(ImportPlan plan) async {
    final resolver = this.resolver;
    if (resolver == null) return;
    final DuplicateMatch? match;
    try {
      match = await p._detector.find(
        plan,
        isCancelled: () => token.isCancelled,
      );
    } on LibraryException catch (e) {
      throw _Failed.one(
        ImportFailure(kind: ImportFailureKind.persistFailed, message: '$e'),
      );
    }
    _checkCancel();
    if (match == null) return;
    final first = plan.files.first;
    final info = DuplicateInfo(
      existing: match.book,
      incomingFileNames: [for (final f in plan.files) f.fileName],
      incomingTitle:
          _firstNonEmpty([request.title]) ??
          (plan.files.length == 1 ? _stem(first.fileName) : first.fileName),
    );
    // A cancel while the question is open ends the wait.
    final decision = await Future.any<DuplicateDecision?>([
      Future.sync(() => resolver.resolve(info)),
      token.whenCancelled.then((_) => null),
    ]);
    if (decision == null) throw _Cancelled(stage);
    _checkCancel();
    switch (decision.choice) {
      case DuplicateChoice.cancel:
        throw _Cancelled(stage);
      case DuplicateChoice.skip:
        throw _Skipped('duplicate of "${match.book.title}"', match.book);
      case DuplicateChoice.keepBoth:
        keptBoth = match.book;
      case DuplicateChoice.replace:
        if (!p._activeBookIds.add(match.book.id)) {
          throw _Failed.one(
            ImportFailure(
              kind: ImportFailureKind.destinationCollision,
              message: 'Book ${match.book.id} is being imported right now.',
            ),
          );
        }
        replacing = match;
    }
  }

  // ---- copy ---------------------------------------------------------------

  Future<List<(RelativePath, CopyStats)>> _copy() async {
    _checkCancel();
    _enter(ImportStage.copying);
    final target = replacing;
    final dirRel = ImportLayout.bookDirectory(target?.book.id ?? bookId);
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
    final markerPath = p._resolver.resolve(
      dirRel.join(ImportLayout.inProgressMarker),
    );
    final taken = <String>{};
    if (target == null) {
      try {
        await fs.createDirectory(dir);
      } on ImportIoException catch (e) {
        throw _Failed.one(_fromIo(e, null, reading: false));
      }
      createdDir = dir;
      final marker = await _io(() => fs.createWrite(markerPath), null);
      await _io(marker.close, null);
    } else {
      // Replace: the new files go next to the old ones, under names the old
      // ones do not use, and the marker tells a crash-recovery that this
      // directory may hold files the book row does not refer to.
      await _ensureBookDirectory(dir);
      if (await _io(() => fs.stat(markerPath), null) == null) {
        replaceCreated.add(markerPath);
        final marker = await _io(() => fs.createWrite(markerPath), null);
        await _io(marker.close, null);
      }
      for (final name in await _io(() => fs.list(dir), null)) {
        taken.add(name.toLowerCase());
      }
    }

    final importId = p._newId();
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
      if (target != null) replaceCreated.add(tempAbs);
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
          if (target != null) {
            replaceCreated
              ..remove(tempAbs)
              ..add(finalAbs);
          }
          bytesDone += file.sizeBytes;
          fileBytes = file.sizeBytes;
          _emit(file.fileName);
          result.add((finalRel, stats));
      }
    }
    return result;
  }

  // ---- copy from documents ------------------------------------------------

  /// Copies every file of a request that holds a document that cannot be
  /// read in place into the new book directory, reading each document once,
  /// straight from the provider (no cache copy), and turns [files] into
  /// ordinary copied files at their final paths. The documents' grants are
  /// released when the import ends (nothing refers to them).
  Future<List<(RelativePath, CopyStats)>> _copyFromDocuments() async {
    _checkCancel();
    _enter(ImportStage.copying);
    final access = p._access!;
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
    final markerPath = p._resolver.resolve(
      dirRel.join(ImportLayout.inProgressMarker),
    );
    final marker = await _io(() => fs.createWrite(markerPath), null);
    await _io(marker.close, null);

    final taken = <String>{};
    final importId = p._newId();
    final result = <(RelativePath, CopyStats)>[];
    final copiedFiles = <ImportSourceFile>[];
    final names = <String>[];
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
      final finalAbs = p._resolver.resolve(finalRel);
      final buffer = Uint8List(p.chunkSize);
      var total = 0;
      var chunks = 0;
      try {
        final writer = await _io(() => fs.createWrite(tempAbs), file.path);
        try {
          final read = await _openCopySource(access, file);
          try {
            while (true) {
              _checkCancel();
              final n = await read.readInto(buffer, buffer.length);
              if (n <= 0) break;
              await writer.write(buffer, n);
              total += n;
              chunks++;
              fileBytes = total;
              _emit(file.fileName, bytesOverride: bytesDone + total);
            }
          } finally {
            await read.close();
          }
          await writer.flush();
        } finally {
          await writer.close();
        }
      } on ImportIoException catch (e) {
        throw _Failed.one(_fromIo(e, file.path, reading: false));
      } on DocumentException catch (e) {
        throw _Failed.one(_fromDocument(e.kind, file.path, file.fileName));
      }
      if (total == 0) {
        throw _Failed.one(
          _fail(
            ImportFailureKind.emptyFile,
            file.path,
            '"${file.fileName}" is empty.',
          ),
        );
      }
      final head = await _readFileHead(tempAbs, file.path);
      if (!headerMatchesFormat(file.format, head)) {
        throw _Failed.one(
          _fail(
            ImportFailureKind.contentMismatch,
            file.path,
            '"${file.fileName}" is not a ${file.format.name} file.',
          ),
        );
      }
      try {
        await fs.rename(tempAbs, finalAbs);
      } on ImportIoException catch (e) {
        throw _Failed.one(_fromIo(e, file.path, reading: false));
      }
      bytesDone += total;
      fileBytes = total;
      result.add((
        finalRel,
        CopyStats(bytes: total, chunks: chunks, bufferSize: buffer.length),
      ));
      copiedFiles.add(
        ImportSourceFile(
          index: file.index,
          path: finalAbs,
          fileName: file.fileName,
          format: file.format,
          sizeBytes: total,
        ),
      );
      if (file.copyFromDocument && file.link?.copyOnce != true) {
        names.add(file.fileName);
      }
    }
    files = copiedFiles;
    copiedFromDocuments = names;
    return result;
  }

  /// Makes sure the directory of a replaced book exists: a linked book has
  /// none. A failed import removes one this call created.
  Future<void> _ensureBookDirectory(String dir) async {
    if (await _io(() => fs.stat(dir), null) != null) return;
    await _io(() => fs.createDirectory(dir, recursive: true), null);
    replaceCreated.add(dir);
  }

  /// Moves the copies [copied] (made into this import's own new directory,
  /// before the duplicate was found) into the directory of the book being
  /// replaced, under names its files do not use, and removes the new
  /// directory. The marker tells crash recovery the directory may hold files
  /// the row does not refer to.
  Future<List<(RelativePath, CopyStats)>> _moveIntoReplaced(
    List<(RelativePath, CopyStats)> copied,
  ) async {
    final dirRel = ImportLayout.bookDirectory(replacing!.book.id);
    final dir = p._resolver.resolve(dirRel);
    final markerPath = p._resolver.resolve(
      dirRel.join(ImportLayout.inProgressMarker),
    );
    await _ensureBookDirectory(dir);
    if (await _io(() => fs.stat(markerPath), null) == null) {
      replaceCreated.add(markerPath);
      final marker = await _io(() => fs.createWrite(markerPath), null);
      await _io(marker.close, null);
    }
    final taken = {
      for (final name in await _io(() => fs.list(dir), null))
        name.toLowerCase(),
    };
    final result = <(RelativePath, CopyStats)>[];
    final moved = <ImportSourceFile>[];
    for (var i = 0; i < files.length; i++) {
      _checkCancel();
      final file = files[i];
      final finalRel = dirRel.join(_uniqueName(_destinationName(file), taken));
      final finalAbs = p._resolver.resolve(finalRel);
      try {
        await fs.rename(file.path, finalAbs);
      } on ImportIoException catch (e) {
        throw _Failed.one(_fromIo(e, file.path, reading: false));
      }
      replaceCreated.add(finalAbs);
      result.add((finalRel, copied[i].$2));
      moved.add(
        ImportSourceFile(
          index: file.index,
          path: finalAbs,
          fileName: file.fileName,
          format: file.format,
          sizeBytes: file.sizeBytes,
          contentHash: file.contentHash,
        ),
      );
    }
    files = moved;
    final own = createdDir;
    createdDir = null;
    if (own != null) await _deleteQuietly(own);
    return result;
  }

  /// The bytes of [file], front to back: the provider's stream for a
  /// document that cannot be read in place, else its descriptor.
  Future<_SequentialSource> _openCopySource(
    DocumentAccess access,
    ImportSourceFile file,
  ) async {
    if (file.copyFromDocument) {
      return _StreamSource(await access.openStream(file.path));
    }
    final doc = await access.open(file.path);
    return _DescriptorSource(
      access,
      doc,
      p._linkedReader!.chunks(file.path, doc),
    );
  }

  Future<Uint8List> _readFileHead(String path, String source) async {
    try {
      final reader = await fs.openRead(path);
      try {
        final buffer = Uint8List(_headBytes);
        var filled = 0;
        while (filled < _headBytes) {
          final view = Uint8List.sublistView(buffer, filled);
          final n = await reader.readInto(view, view.length);
          if (n <= 0) break;
          filled += n;
        }
        return Uint8List.sublistView(buffer, 0, filled);
      } finally {
        await reader.close();
      }
    } on ImportIoException catch (e) {
      throw _Failed.one(_fromIo(e, source, reading: false));
    }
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

  /// Reads every linked document's metadata through its descriptor; the
  /// format comes from the display name (design L3).
  Future<List<ImportedFile>> _readLinkedMetadata() async {
    _enter(ImportStage.readingMetadata);
    final failures = <ImportFailure>[];
    final imported = <ImportedFile>[];
    for (final file in files) {
      _checkCancel();
      fileIndex = file.index;
      _emit(file.fileName);
      final link = file.link!;
      try {
        final metadata = await _withDocument(
          file.path,
          (doc) => p._linkedReader!.readMetadata(file.path, doc, file.format),
        );
        imported.add(
          ImportedFile(
            sourcePath: file.path,
            relativePath: _linkedDisplayPath(file),
            contentHash: file.contentHash!,
            metadata: metadata,
            copy: const CopyStats(bytes: 0, chunks: 0, bufferSize: 0),
            sizeBytes: file.sizeBytes,
            link: LinkedLocation(
              documentUri: link.documentUri,
              grantUri: link.grantUri,
              displayName: link.displayName,
              modifiedAt: DateTime.fromMillisecondsSinceEpoch(
                file.modifiedAtMs ?? 0,
                isUtc: true,
              ),
            ),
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
      } on DocumentException catch (e) {
        failures.add(_fromDocument(e.kind, file.path, file.fileName));
      }
    }
    if (failures.isNotEmpty) throw _Failed(failures);
    return imported;
  }

  /// The stored `relative_path` of a linked part (design L4): its display
  /// path inside the link, made a valid relative path. Never resolved under
  /// the storage root as a file Golpo owns.
  String _linkedDisplayPath(ImportSourceFile file) {
    final display = file.link?.displayPath;
    if (display != null) {
      final parsed = RelativePath.tryParse(display);
      if (parsed != null) return parsed.value;
    }
    return _destinationName(file);
  }

  // ---- persist ------------------------------------------------------------

  Future<LibraryBook> _persist(List<ImportedFile> imported) async {
    _checkCancel();
    // From here on the import is not cancellable.
    _enter(ImportStage.persisting);
    bytesDone = _bytesTotal;
    _emit(files.first.fileName);
    final dirRel = ImportLayout.bookDirectory(bookId);
    final chapters = _chapters(imported);
    var title = _title(imported);
    final twin = keptBoth;
    if (twin != null) {
      // Keep both: the new book gets a numbered title; the original is
      // not touched.
      title = disambiguateTitle(title, [
        twin.title,
        for (final s in await p._repo.listChildren(request.parentId)) s.title,
      ]);
    }
    final coverRel = await _persistCover(imported);
    var draft = NewBook(
      id: bookId,
      title: title,
      parentId: request.parentId,
      coverPath: coverRel?.value,
      author: _author(imported) ?? _firstNonEmpty([request.author]),
      sourceId: request.sourceId,
      sourceUrl: request.sourceUrl,
      contentHash: bookContentHash([for (final f in imported) f.contentHash]),
      files: _bookFiles(imported, dirRel),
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
    // Committed: the files and the cover belong to the book now. A hook that
    // chose another cover leaves ours unused.
    final unused = book.coverPath == coverRel?.value
        ? <String>[]
        : coverCreated;
    for (final path in unused) {
      try {
        await fs.delete(path);
      } on ImportIoException {
        // An unused cover is harmless; nothing refers to it.
      }
    }
    coverCreated.clear();
    await _keepFileDetails(book.id, imported);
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

  /// Stores the narrator, series and ISBN the files' tags carry, as the
  /// file's own values (complete-book-details D1). A failure here never fails
  /// an import: the details are filled again by the one-time reading of the
  /// existing books, which does not mark a book done before it succeeded.
  Future<void> _keepFileDetails(String id, List<ImportedFile> imported) async {
    final details = fileDetailsOf([for (final f in imported) f.metadata]);
    if (details == null) return;
    try {
      await p._repo.fillMissingDetails(
        id,
        details: details,
        source: const DetailSource.file(),
      );
    } on Object {
      // Best effort; see above. Nothing of the tags goes into a message.
    }
  }

  /// The book's chapters on its own timeline: each file's embedded chapters
  /// shifted by the length of the files before it. When some files have
  /// chapters and others do not, each file without chapters becomes one
  /// chapter named by its title tag, else its file name, so every part of
  /// the book is reachable. A book with no embedded chapters at all stores
  /// none and playback derives them (one per file, or one for the book).
  List<NewBookChapter> _chapters(List<ImportedFile> imported) {
    final named = request.fileTitles;
    if (named != null && named.length == imported.length) {
      return _namedChapters(imported, named);
    }
    if (imported.every((f) => f.metadata.chapters.isEmpty)) return const [];
    var offset = 0;
    final chapters = <NewBookChapter>[];
    for (final f in imported) {
      final durationMs = f.metadata.duration.inMilliseconds;
      if (f.metadata.chapters.isEmpty) {
        if (durationMs > 0) {
          chapters.add(
            NewBookChapter(
              title:
                  _firstNonEmpty([f.metadata.title, _stem(f.fileName)]) ??
                  'Part ${imported.indexOf(f) + 1}',
              startMs: offset,
              endMs: offset + durationMs,
            ),
          );
        }
      }
      for (final c in f.metadata.chapters) {
        chapters.add(
          NewBookChapter(
            title: c.title,
            startMs: offset + c.start.inMilliseconds,
            endMs: offset + c.end.inMilliseconds,
          ),
        );
      }
      offset += durationMs;
    }
    return chapters;
  }

  /// A download's chapters: its embedded ones are kept, a file without any
  /// becomes one chapter named by the source's title for it, else "Part N"
  /// (the staged file's name is a number and says nothing).
  List<NewBookChapter> _namedChapters(
    List<ImportedFile> imported,
    List<String?> named,
  ) {
    var offset = 0;
    final chapters = <NewBookChapter>[];
    for (var i = 0; i < imported.length; i++) {
      final f = imported[i];
      final durationMs = f.metadata.duration.inMilliseconds;
      if (f.metadata.chapters.isEmpty) {
        if (durationMs > 0) {
          chapters.add(
            NewBookChapter(
              title: _firstNonEmpty([named[i]]) ?? 'Part ${i + 1}',
              startMs: offset,
              endMs: offset + durationMs,
            ),
          );
        }
      }
      for (final c in f.metadata.chapters) {
        chapters.add(
          NewBookChapter(
            title: c.title,
            startMs: offset + c.start.inMilliseconds,
            endMs: offset + c.end.inMilliseconds,
          ),
        );
      }
      offset += durationMs;
    }
    return chapters;
  }

  List<NewBookFile> _bookFiles(List<ImportedFile> imported, RelativePath dir) =>
      [
        for (final f in imported)
          NewBookFile(
            relativePath: f.link != null
                ? f.relativePath
                : f.relativePath.substring(dir.value.length + 1),
            durationMs: f.metadata.duration.inMilliseconds,
            sizeBytes: f.sizeBytes,
            link: f.link,
          ),
      ];

  /// Swaps the existing book's content for the copied files, then removes
  /// the old files. Order, for crash safety: new files are complete in the
  /// book directory (marker present) -> one database transaction swaps the
  /// rows -> old files deleted -> marker deleted. A crash before the commit
  /// leaves the old book whole (recovery removes the new files); a crash
  /// after it leaves the new book whole (recovery removes the old files).
  Future<LibraryBook> _persistReplace(
    DuplicateMatch target,
    List<ImportedFile> imported,
  ) async {
    _checkCancel();
    // From here on the import is not cancellable.
    _enter(ImportStage.persisting);
    bytesDone = _bytesTotal;
    _emit(files.first.fileName);
    final id = target.book.id;
    final dirRel = ImportLayout.bookDirectory(id);
    final newFiles = _bookFiles(imported, dirRel);
    final hash = bookContentHash([for (final f in imported) f.contentHash]);
    // Old copies are deleted after the commit: without a copied new file
    // there is no marker yet, and a crash must leave something to find them.
    final markerPath = p._resolver.resolve(
      dirRel.join(ImportLayout.inProgressMarker),
    );
    if (target.files.any((f) => f.link == null) &&
        await _io(() => fs.stat(markerPath), null) == null) {
      replaceCreated.add(markerPath);
      final marker = await _io(() => fs.createWrite(markerPath), null);
      await _io(marker.close, null);
    }
    LibraryBook book;
    try {
      book = await p._repo.replaceBookContent(
        id,
        contentHash: hash,
        files: newFiles,
        chapters: _chapters(imported),
      );
    } on Object catch (e) {
      // The transaction rolled back, unless the commit went through and the
      // error came after it.
      final now = await _committedDetails(id);
      final committed =
          now != null &&
          now.files.length == newFiles.length &&
          [
            for (var i = 0; i < newFiles.length; i++)
              now.files[i].relativePath == newFiles[i].relativePath,
          ].every((same) => same);
      if (!committed) {
        throw _Failed.one(
          ImportFailure(kind: ImportFailureKind.persistFailed, message: '$e'),
        );
      }
      book = now.book;
    }
    // Committed: the new files belong to the book now.
    replaceCreated.clear();
    var oldGone = true;
    for (final old in target.files) {
      // A linked part is the user's own file: never deleted (design L5).
      if (old.link != null) continue;
      try {
        await fs.delete(p._resolver.resolve(dirRel.join(old.relativePath)));
      } on ImportIoException {
        oldGone = false;
      }
    }
    if (oldGone) {
      try {
        await fs.delete(markerPath);
        // A book that is linked now keeps nothing in its directory.
        final dir = p._resolver.resolve(dirRel);
        if ((await fs.list(dir)).isEmpty) await fs.delete(dir);
      } on ImportIoException {
        // Cleared on next start.
      }
    }
    // The old documents' grants that no part refers to any more (design L5;
    // the user's own files stay where they are).
    await GrantReleaser(p._repo, p._access).releaseUnused({
      for (final old in target.files)
        if (old.link != null) old.link!.grantUri,
    });
    return book;
  }

  Future<BookDetails?> _committedDetails(String id) async {
    try {
      return await p._repo.getBook(id);
    } on Object {
      return null;
    }
  }

  Future<LibraryBook?> _committedBook() async {
    try {
      final item = await p._repo.getItem(bookId);
      return item is LibraryBook ? item : null;
    } on Object {
      return null;
    }
  }

  /// One file: its title tag, else the requested title (a folder name), else
  /// the file name. Several files: the album when the parts that have one
  /// agree on it, else the requested title, else the first part's album,
  /// else the first file name.
  String _title(List<ImportedFile> imported) {
    final first = imported.first;
    final stem = _stem(first.fileName);
    if (request.requestedTitleWins) {
      final chosen = _firstNonEmpty([request.title]);
      if (chosen != null) return chosen;
    }
    final candidates = imported.length == 1
        ? [first.metadata.title, request.title, stem]
        : [
            _consistent([for (final f in imported) f.metadata.album]),
            request.title,
            first.metadata.album,
            stem,
          ];
    return _firstNonEmpty(candidates) ?? 'Untitled';
  }

  /// One file: its author tag. Several files: the author when the parts that
  /// have one agree on it, else none (a folder of mixed authors has no
  /// single author).
  String? _author(List<ImportedFile> imported) {
    final authors = [for (final f in imported) f.metadata.author];
    return imported.length == 1
        ? _firstNonEmpty(authors)
        : _consistent(authors);
  }

  // ---- cover --------------------------------------------------------------

  /// Stores the book's cover under `Covers/<book id>.jpg` and returns its
  /// path relative to the storage root, or null when there is no cover (or it
  /// could not be written: a cover never fails an import).
  ///
  /// The first embedded cover of the parts, in play order, wins (the reader
  /// has already re-encoded it to the bounded size); else
  /// [ImportRequest.coverFilePath] is read and re-encoded the same way.
  Future<RelativePath?> _persistCover(List<ImportedFile> imported) async {
    CoverImage? cover;
    for (final f in imported) {
      cover = f.metadata.cover;
      if (cover != null) break;
    }
    cover ??= await _readCoverFile(request.coverFilePath);
    cover ??= await _readCoverDocument(request.coverDocument);
    if (cover == null) return null;
    final rel = ImportLayout.coverPath(bookId);
    final dir = p._resolver.resolve(
      RelativePath.parse(ImportLayout.coversDirectory),
    );
    final temp = p._resolver.resolve(
      RelativePath.parse(
        '${ImportLayout.coversDirectory}/'
        '${ImportLayout.tempPrefix}$bookId-cover${ImportLayout.tempSuffix}',
      ),
    );
    final target = p._resolver.resolve(rel);
    try {
      await fs.createDirectory(dir, recursive: true);
      final root = await fs.resolveLinks(p._resolver.root.path);
      final real = await fs.resolveLinks(dir);
      if (!real.startsWith('$root/') && !real.startsWith('$root\\')) {
        return null;
      }
      coverCreated.add(temp);
      final writer = await fs.createWrite(temp);
      try {
        await writer.write(cover.bytes, cover.bytes.length);
        await writer.flush();
      } finally {
        await writer.close();
      }
      await fs.delete(target);
      await fs.rename(temp, target);
      coverCreated
        ..remove(temp)
        ..add(target);
      return rel;
    } on ImportIoException {
      await _deleteQuietly(temp);
      coverCreated.clear();
      return null;
    }
  }

  /// Reads and re-encodes the image at [path]; null when there is none or it
  /// is unusable. At most [CoverLimits.maxInputBytes] are read.
  Future<CoverImage?> _readCoverFile(String? path) async {
    if (path == null) return null;
    try {
      final info = await fs.stat(path);
      if (info == null ||
          !info.isFile ||
          info.sizeBytes <= 0 ||
          info.sizeBytes > CoverLimits.maxInputBytes) {
        return null;
      }
      final bytes = Uint8List(info.sizeBytes);
      final reader = await fs.openRead(path);
      try {
        var filled = 0;
        while (filled < bytes.length) {
          final view = Uint8List.sublistView(bytes, filled);
          final n = await reader.readInto(view, view.length);
          if (n <= 0) break;
          filled += n;
        }
        if (filled != bytes.length) return null;
      } finally {
        await reader.close();
      }
      return reencodeCover(bytes);
    } on ImportIoException {
      return null;
    }
  }

  /// Reads and re-encodes the linked image [source] through its descriptor;
  /// null when there is none or it is unusable.
  Future<CoverImage?> _readCoverDocument(LinkedSource? source) async {
    final access = p._access;
    final linked = p._linkedReader;
    if (source == null || access == null || linked == null) return null;
    OpenedDocument? doc;
    try {
      doc = await access.open(source.documentUri);
      if (doc.sizeBytes <= 0 || doc.sizeBytes > CoverLimits.maxInputBytes) {
        return null;
      }
      final bytes = Uint8List(doc.sizeBytes);
      final reader = linked.chunks(source.documentUri, doc);
      try {
        var filled = 0;
        while (filled < bytes.length) {
          final view = Uint8List.sublistView(bytes, filled);
          final n = await reader.readInto(view, view.length);
          if (n <= 0) break;
          filled += n;
        }
        if (filled != bytes.length) return null;
      } finally {
        await reader.close();
      }
      return reencodeCover(bytes);
    } on Object {
      // A cover never fails an import.
      return null;
    } finally {
      if (doc != null) {
        try {
          await access.close(doc.handle);
        } on Object {
          // Closing twice or a dead handle is harmless.
        }
      }
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await fs.delete(path);
    } on ImportIoException {
      // Left behind; cleanUpStaleImports removes temp names on next start.
    }
  }

  // ---- helpers ------------------------------------------------------------

  Future<void> _cleanUp() async {
    // A failed replace removes only what it created; the old book stays.
    // The marker goes last, so a failure here is repaired on next start.
    final created = List.of(replaceCreated.reversed);
    replaceCreated.clear();
    for (final path in created) {
      try {
        await fs.delete(path);
      } on ImportIoException {
        // The marker (if this import created it) or the file stays behind
        // and cleanUpStaleImports removes it later.
      }
    }
    for (final path in List.of(coverCreated.reversed)) {
      await _deleteQuietly(path);
    }
    coverCreated.clear();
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
        fileCount: request.sourceCount,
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

/// The one value all non-empty [values] agree on (ignoring case and
/// surrounding space), as written in the first of them; null when none or
/// when they differ.
String? _consistent(Iterable<String?> values) {
  String? first;
  for (final v in values) {
    final t = v?.trim();
    if (t == null || t.isEmpty) continue;
    if (first == null) {
      first = t;
    } else if (first.toLowerCase() != t.toLowerCase()) {
      return null;
    }
  }
  return first;
}

String? _firstNonEmpty(Iterable<String?> values) {
  for (final v in values) {
    final t = v?.trim();
    if (t != null && t.isNotEmpty) return t;
  }
  return null;
}

/// One file's bytes read front to back while copying from a document.
abstract interface class _SequentialSource {
  Future<int> readInto(Uint8List buffer, int length);
  Future<void> close();
}

final class _StreamSource implements _SequentialSource {
  _StreamSource(this._stream);

  final DocumentByteStream _stream;

  @override
  Future<int> readInto(Uint8List buffer, int length) =>
      _stream.readInto(buffer, length);

  @override
  Future<void> close() => _stream.close();
}

final class _DescriptorSource implements _SequentialSource {
  _DescriptorSource(this._access, this._doc, this._reader);

  final DocumentAccess _access;
  final OpenedDocument _doc;
  final ChunkReader _reader;

  @override
  Future<int> readInto(Uint8List buffer, int length) =>
      _reader.readInto(buffer, length);

  @override
  Future<void> close() async {
    try {
      await _reader.close();
    } finally {
      await _access.close(_doc.handle);
    }
  }
}
