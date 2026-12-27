import 'dart:async';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/import/import_flow.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/enrichment/enriching_library_importer.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

/// Runs imports against the library. The seam the import flow talks to, so
/// the progress sheet (2.11) and the duplicate dialog (2.12) can plug in
/// without touching the picker flow.
abstract interface class LibraryImporter {
  /// Imports each path as its own book into [parentId] (the root when null).
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  });

  /// Links each of [sources] in place as its own book into [parentId] (the
  /// root when null); nothing is copied (Android, iOS).
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  });

  /// Imports the folder at [path] (see [FolderImporter]).
  Future<ImportSummary> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  });

  /// Removes what a crashed import left behind; see
  /// [ImportPipeline.cleanUpStaleImports].
  Future<void> cleanUpStaleImports();
}

/// Reads tags in a short-lived isolate, so parsing a big file's header and
/// duration never blocks the UI thread. Wraps [inner] (which must be a const,
/// sendable object).
class IsolateMetadataReader implements MetadataReader {
  const IsolateMetadataReader(this.inner);

  final MetadataReader inner;

  @override
  Future<AudioMetadata> read(String location, {AudioFormat? format}) =>
      Isolate.run(() => inner.read(location, format: format));
}

/// The [LibraryImporter] on the core pipeline: preflight validation, the
/// isolate copy engine and the tag metadata reader.
///
/// Duplicates go to [duplicateResolver] (the app passes the one that pauses
/// the import on the duplicate dialog); the default skips them.
class CoreLibraryImporter implements LibraryImporter {
  CoreLibraryImporter({
    required LibraryRepository repository,
    required StorageRoot storageRoot,
    DuplicateResolver duplicateResolver = const FixedDuplicateResolver(
      DuplicateChoice.skip,
    ),
    DocumentAccess? documentAccess,
    int? grantLimit,
    Future<Set<String>> Function()? keepGrants,
  }) : this._(
         repository,
         storageRoot,
         duplicateResolver,
         const IoImportFileSystem(),
         const IsolateMetadataReader(TagMetadataReader()),
         documentAccess,
         grantLimit,
         keepGrants,
       );

  CoreLibraryImporter._(
    LibraryRepository repository,
    StorageRoot storageRoot,
    DuplicateResolver duplicateResolver,
    IoImportFileSystem fileSystem,
    MetadataReader reader,
    DocumentAccess? documentAccess,
    this._grantLimit,
    this._keepGrants,
  ) : _fileSystem = fileSystem,
      _pipeline = ImportPipeline(
        repository: repository,
        metadataReader: reader,
        storageRoot: storageRoot,
        fileSystem: fileSystem,
        copyEngine: const IsolateCopyEngine(),
        hooks: ImportHooks(
          validateFile: ImportPreflight(
            fileSystem: fileSystem,
            metadataReader: reader,
          ).check,
        ),
        duplicateResolver: duplicateResolver,
        // The pipeline runs on the root isolate, so the method channel is
        // used from there; only descriptors and the tag reading cross into
        // isolates.
        documentAccess: documentAccess,
        linkedReader: documentAccess == null
            ? null
            : const FdLinkedDocumentReader(),
      ),
      _hasDocuments = documentAccess != null,
      _documents = documentAccess,
      _repository = repository;

  final IoImportFileSystem _fileSystem;
  final ImportPipeline _pipeline;
  final LibraryRepository _repository;
  final bool _hasDocuments;
  final DocumentAccess? _documents;

  /// The platform's persisted-grant limit (design L2); null: no budget.
  final int? _grantLimit;

  /// Grants held for something other than a book (the watched folder).
  final Future<Set<String>> Function()? _keepGrants;

  @override
  Future<ImportSummary> importLinked(
    List<LinkedSource> sources, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) {
    if (!_hasDocuments) {
      throw StateError('Linking files needs DocumentAccess.');
    }
    // One linked request per pick: every source is its own book.
    return ImportBatch(_pipeline, grantLimit: _grantLimit).run(
      [
        for (final source in sources)
          ImportRequest(linkedSources: [source], parentId: parentId),
      ],
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  @override
  Future<ImportSummary> importFiles(
    List<String> paths, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) {
    return ImportBatch(_pipeline).run(
      [
        for (final path in paths)
          ImportRequest(sourcePaths: [path], parentId: parentId),
      ],
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  @override
  Future<ImportSummary> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
  }) async {
    final importer = FolderImporter(
      pipeline: _pipeline,
      repository: _repository,
      lister: _fileSystem,
      documentAccess: _documents,
    );
    // Android and iOS hand over the address of a folder with a kept grant:
    // it is linked in place as one book (design L8, L11).
    final documents = _documents;
    final bookmark = path.startsWith('bookmark:');
    final linked = bookmark || path.startsWith('content://');
    final result = documents != null && linked
        ? await importer.importLinkedFolder(
            path,
            // A bookmark's address says nothing about the folder.
            displayName: bookmark
                ? (await documents.stat([path])).single.displayName ?? 'Folder'
                : treeDisplayName(path),
            parentId: parentId,
            cancelToken: cancelToken,
            onProgress: onProgress,
          )
        : await importer.importFolder(
            path,
            parentId: parentId,
            cancelToken: cancelToken,
            onProgress: onProgress,
          );
    return result.summary;
  }

  @override
  Future<void> cleanUpStaleImports() async {
    await _pipeline.cleanUpStaleImports();
    // Grants no book part refers to (a crash, a failed release) must not
    // leak into the platform limit; nothing has been imported yet (design L2).
    await _pipeline.releaseOrphanGrants(keep: await _keepGrants?.call() ?? {});
  }
}

/// The folder's name in a document tree URI such as
/// `content://com.android.externalstorage.documents/tree/primary%3AAudio%2FDune`
/// (its last path segment, decoded, after the last `/` or `:`); a tree URI
/// has no readable name of its own.
String treeDisplayName(String treeUri) {
  final segments = Uri.parse(treeUri).pathSegments;
  final id = segments.isEmpty ? '' : segments.last;
  final name = id.split(RegExp(r'[/:]')).where((s) => s.isNotEmpty);
  return name.isEmpty ? 'Folder' : name.last;
}

/// The importer over the open library and the storage root.
final libraryImporterProvider = FutureProvider<LibraryImporter>((ref) async {
  final access = ref.read(documentAccessProvider);
  int? grantLimit;
  if (access is GrantLimitSource) {
    grantLimit = await (access as GrantLimitSource).platformGrantLimit();
  }
  final core = CoreLibraryImporter(
    repository: await ref.watch(libraryRepositoryProvider.future),
    storageRoot: await ref.watch(storageRootProvider.future),
    duplicateResolver: ref.read(duplicateResolverProvider),
    documentAccess: access,
    grantLimit: grantLimit,
    // The watched folder's grant is referenced by no book.
    keepGrants: () async {
      final db = await ref.read(libraryDatabaseProvider.future);
      final uri = await DriftSettingsStore(db)
          .getString(watchedFolderTreeSettingKey);
      return {if (uri != null && uri.isNotEmpty) uri};
    },
  );
  // Imported books are looked up by metadata plugins in the background
  // (design W10); the import never waits for it.
  return EnrichingLibraryImporter(core, ref.read(enrichAfterImportProvider));
});

/// Cleans up what a crashed import left behind, once per run, after the first
/// frame (the database provider waits for it). Imports wait for this. A
/// failure here is not fatal: the next start tries again.
final staleImportCleanupProvider = FutureProvider<void>((ref) async {
  try {
    final importer = await ref.watch(libraryImporterProvider.future);
    await importer.cleanUpStaleImports();
  } on Object {
    // Leftovers are removed on the next start.
  }
});
