/// Imports a directory as a book, or as a library folder of books.
library;

import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/document_tree_lister.dart';
import 'directory_lister.dart';
import 'folder_plan.dart';
import 'folder_scan.dart';
import 'import_batch.dart';
import 'import_cancel_token.dart';
import 'import_duplicates.dart';
import 'import_models.dart';
import 'import_pipeline.dart';
import 'import_rejection.dart';
import 'import_summary.dart';

/// What [FolderImporter.importFolder] did.
final class FolderImportResult {
  const FolderImportResult({
    required this.summary,
    required this.plan,
    this.createdFolderIds = const [],
    this.scanError,
  });

  /// Imported, rejected, skipped and not-attempted books. A folder with no
  /// audio is one rejected entry named after the folder with
  /// [RejectionReason.noAudioFound]; a folder over the limits is one with
  /// [RejectionReason.folderTooLarge].
  final ImportSummary summary;

  /// The plan that was executed; null when scanning failed.
  final FolderImportPlan? plan;

  /// Library folders that were created and still exist (the ones left empty
  /// by a cancel or by rejections are removed again).
  final List<String> createdFolderIds;

  /// Why the folder could not be planned, when it could not.
  final FolderScanException? scanError;

  /// True when the folder (or all it holds) has no supported audio.
  bool get noAudioFound =>
      summary.rejected.any((r) => r.reason == RejectionReason.noAudioFound);

  /// Entries left out of the import, with reasons.
  List<IgnoredEntry> get ignored => plan?.ignored ?? const [];
}

/// Scans a folder, plans books and library folders ([planFolderImport]) and
/// runs the plan through [ImportBatch], so progress, cancel, rejection
/// reasons, duplicate handling and the summary work as for any import.
///
/// Library folders are created before their books are imported (a book
/// needs its parent) and the folders that end up empty (everything inside
/// was cancelled, rejected or skipped) are removed again, so a cancel leaves
/// the books that finished, no partial book, and no empty folder. Children
/// of created folders are put in plan order.
final class FolderImporter {
  FolderImporter({
    required this._pipeline,
    required LibraryRepository repository,
    this._lister,
    DocumentAccess? documentAccess,
    this.limits = const FolderImportLimits(),
  }) : _repo = repository,
       _access = documentAccess;

  final ImportPipeline _pipeline;
  final LibraryRepository _repo;
  final DirectoryLister? _lister;
  final DocumentAccess? _access;

  /// Depth and size bounds of the scan.
  final FolderImportLimits limits;

  /// Imports the folder at [path] into [parentId] (the library root when
  /// null). Cancel with [cancelToken].
  Future<FolderImportResult> importFolder(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
    DuplicateResolver? duplicateResolver,
  }) async {
    final lister = _lister;
    if (lister == null) {
      throw StateError('importFolder needs a DirectoryLister');
    }
    return _run(
      path,
      lister,
      parentId: parentId,
      cancelToken: cancelToken,
      onProgress: onProgress,
      duplicateResolver: duplicateResolver,
    );
  }

  /// Links the folder the user granted with ONE tree grant ([treeUri]) in
  /// place (add-library L1, L8): the same plan as [importFolder] (natural
  /// sort, subfolders become a library folder of books, disc folders
  /// merge), every part a linked document under that grant with its display
  /// path inside the tree as `relative_path`, and the cover image read
  /// through the descriptor reader. [displayName] names the folder (a tree
  /// URI has no readable name).
  ///
  /// The tree grant is released again when no book refers to it afterwards
  /// (no audio, cancel, everything failed or skipped, scan failure); it is
  /// never released while a book refers to it. The pipeline must have been
  /// built with `documentAccess` and `linkedReader`.
  Future<FolderImportResult> importLinkedFolder(
    String treeUri, {
    required String displayName,
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
    DuplicateResolver? duplicateResolver,
  }) async {
    final access = _access;
    if (access == null) {
      throw StateError('importLinkedFolder needs a DocumentAccess');
    }
    final lister = DocumentTreeLister(access, treeUri, limits: limits);
    try {
      return await _run(
        treeUri,
        lister,
        parentId: parentId,
        cancelToken: cancelToken,
        onProgress: onProgress,
        duplicateResolver: duplicateResolver,
        displayName: displayName,
        linked: lister,
      );
    } finally {
      await _releaseTreeIfUnused(access, treeUri);
    }
  }

  Future<void> _releaseTreeIfUnused(DocumentAccess access, String tree) async {
    try {
      if ((await _repo.referencedGrantUris()).contains(tree)) return;
      await access.releaseGrant(tree);
    } on Object {
      // Unknown usage: keeping one unused grant is the safe side; a later
      // sweep releases it.
    }
  }

  Future<FolderImportResult> _run(
    String path,
    DirectoryLister lister, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
    DuplicateResolver? duplicateResolver,
    String? displayName,
    DocumentTreeLister? linked,
  }) async {
    final token = cancelToken ?? ImportCancelToken();
    ScannedFolder tree;
    try {
      tree = await scanFolder(
        lister,
        path,
        limits: limits,
        isCancelled: () => token.isCancelled,
      );
    } on FolderScanException catch (e) {
      return _failed(displayName ?? path, e);
    }
    if (displayName != null) {
      tree = ScannedFolder(
        name: displayName,
        path: tree.path,
        files: tree.files,
        folders: tree.folders,
      );
    }
    if (token.isCancelled) {
      return FolderImportResult(
        summary: ImportSummary(notAttempted: [tree.name], cancelled: true),
        plan: null,
      );
    }
    final FolderImportPlan plan;
    try {
      plan = planFolderImport(tree, limits: limits);
    } on FolderScanException catch (e) {
      return _failed(displayName ?? path, e);
    }
    final root = plan.root;
    if (root == null) {
      return FolderImportResult(
        summary: ImportSummary(
          rejected: [
            RejectedFile(
              fileName: tree.name,
              reason: RejectionReason.noAudioFound,
              requestIndex: 0,
            ),
          ],
        ),
        plan: plan,
      );
    }

    final created = <_CreatedFolder>[];
    final requests = <ImportRequest>[];
    try {
      await _materialise(root, parentId, created, requests, linked);
    } on Object {
      await _remove(created);
      rethrow;
    }

    final summary = await ImportBatch(_pipeline).run(
      requests,
      cancelToken: token,
      onProgress: onProgress,
      duplicateResolver: duplicateResolver,
    );

    final bookIds = {
      for (final b in summary.imported) b.requestIndex: b.bookId,
    };
    await _tidy(created, bookIds);
    final kept = <String>[];
    for (final folder in created) {
      if (await _repo.getItem(folder.id) != null) kept.add(folder.id);
    }
    return FolderImportResult(
      summary: summary,
      plan: plan,
      createdFolderIds: kept,
    );
  }

  FolderImportResult _failed(String path, FolderScanException e) {
    final tooLarge =
        e.kind == FolderScanErrorKind.tooDeep ||
        e.kind == FolderScanErrorKind.tooManyEntries;
    final name = path.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty);
    return FolderImportResult(
      summary: ImportSummary(
        rejected: [
          RejectedFile(
            fileName: name.isEmpty ? path : name.last,
            reason: tooLarge
                ? RejectionReason.folderTooLarge
                : e.kind == FolderScanErrorKind.notAFolder
                ? RejectionReason.fileMissing
                : RejectionReason.unreadableSource,
            requestIndex: 0,
          ),
        ],
      ),
      plan: null,
      scanError: e,
    );
  }

  /// Creates the library folders of [item] under [parentId] and appends the
  /// request of every book in plan order.
  Future<void> _materialise(
    PlannedItem item,
    String? parentId,
    List<_CreatedFolder> created,
    List<ImportRequest> requests,
    DocumentTreeLister? linked,
  ) async {
    switch (item) {
      case PlannedBook():
        if (linked == null) {
          requests.add(
            ImportRequest(
              sourcePaths: [for (final p in item.parts) p.path],
              parentId: parentId,
              title: item.title,
              coverFilePath: item.coverFilePath,
            ),
          );
        } else {
          final cover = item.coverFilePath;
          requests.add(
            ImportRequest(
              linkedSources: [
                for (final p in item.parts) _source(linked, p.path),
              ],
              parentId: parentId,
              title: item.title,
              coverDocument: cover == null ? null : _source(linked, cover),
            ),
          );
        }
      case PlannedFolder():
        final folder = await _repo.createFolder(
          title: item.title,
          parentId: parentId,
        );
        final record = _CreatedFolder(folder.id);
        created.add(record);
        for (final child in item.children) {
          final before = created.length;
          final firstRequest = requests.length;
          await _materialise(child, folder.id, created, requests, linked);
          // Record the child's place for the final ordering.
          if (child is PlannedBook) {
            record.order.add(_Slot.request(firstRequest));
          } else {
            record.order.add(_Slot.folder(created[before].id));
          }
        }
    }
  }

  /// The linked source of the document at scanned [path]: one grant, the
  /// tree's, covers every part.
  LinkedSource _source(DocumentTreeLister lister, String path) {
    final entry = lister.entryAt(path)!;
    return LinkedSource(
      documentUri: entry.uri,
      displayName: entry.displayName,
      grantUri: lister.treeUri,
      sizeBytes: entry.sizeBytes,
      modifiedAtMs: entry.lastModifiedMs,
      displayPath: entry.relativePath,
    );
  }

  /// Removes folders that ended up empty (deepest first) and puts the
  /// children of the rest in plan order.
  Future<void> _tidy(
    List<_CreatedFolder> created,
    Map<int, String> bookIds,
  ) async {
    for (final folder in created.reversed) {
      final children = await _repo.listChildren(folder.id);
      if (children.isEmpty) {
        await _repo.delete(folder.id);
        continue;
      }
      final present = {for (final c in children) c.id};
      final ordered = <String>[];
      for (final slot in folder.order) {
        final id = slot.folderId ?? bookIds[slot.requestIndex];
        if (id != null && present.contains(id)) ordered.add(id);
      }
      final inOrder = [for (final c in children) c.id];
      if (ordered.length == present.length &&
          ordered.toSet().length == ordered.length &&
          !_sameList(ordered, inOrder)) {
        await _repo.reorder(folder.id, ordered);
      }
    }
  }

  Future<void> _remove(List<_CreatedFolder> created) async {
    for (final folder in created.reversed) {
      try {
        await _repo.delete(folder.id);
      } on LibraryException {
        // Already gone with its parent.
      }
    }
  }
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final class _Slot {
  _Slot.request(int index) : requestIndex = index, folderId = null;
  _Slot.folder(String id) : folderId = id, requestIndex = -1;
  final int requestIndex;
  final String? folderId;
}

final class _CreatedFolder {
  _CreatedFolder(this.id);
  final String id;
  final List<_Slot> order = [];
}
