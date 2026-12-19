/// The Android folder the user chose (persisted tree access) as a
/// [WatchedFolderSource], over the `documents` channel's `listTree` (which
/// returns size and modified time for every entry).
library;

import '../import/folder_plan.dart';
import '../import/import_models.dart';
import '../linked/document_access.dart';
import 'watched_folder.dart';

/// Lists the files directly inside the tree [treeUri]. A file is imported as
/// a one-time copy (`LinkedSource.copyOnce`): it is never linked, and the
/// tree grant is never released by an import. Android tree access has no
/// delete call, so [removeSource] returns false and the content hash keeps a
/// copied file from being imported again.
final class DocumentTreeWatchedFolder implements WatchedFolderSource {
  const DocumentTreeWatchedFolder(this._access, this.treeUri);

  final DocumentAccess _access;

  /// The persisted tree grant the user chose.
  final String treeUri;

  /// Nested folders are not watched: only the folder's own files are listed
  /// and anything deeper is ignored, never an error.
  static const FolderImportLimits _limits = FolderImportLimits(
    maxDepth: 0,
    ignoreDeeper: true,
  );

  @override
  Future<List<WatchedFile>> list() async {
    final List<DocumentEntry> entries;
    try {
      entries = await _access.listTree(treeUri, limits: _limits);
    } on DocumentException catch (e) {
      throw WatchedFolderException(switch (e.kind) {
        DocumentErrorKind.revoked => WatchedFolderErrorKind.accessRevoked,
        DocumentErrorKind.notFound => WatchedFolderErrorKind.gone,
        _ => WatchedFolderErrorKind.other,
      }, e.message);
    }
    return [
      for (final e in entries)
        if (!e.isDirectory && !e.relativePath.contains('/'))
          WatchedFile(
            name: e.displayName,
            location: e.uri,
            sizeBytes: e.sizeBytes ?? 0,
            modifiedAtMs: e.lastModifiedMs,
          ),
    ];
  }

  @override
  ImportRequest requestFor(WatchedFile file) => ImportRequest(
    linkedSources: [
      LinkedSource(
        documentUri: file.location,
        displayName: file.name,
        grantUri: treeUri,
        sizeBytes: file.sizeBytes,
        modifiedAtMs: file.modifiedAtMs,
        copyOnce: true,
      ),
    ],
  );

  @override
  Future<bool> removeSource(WatchedFile file) async => false;
}
