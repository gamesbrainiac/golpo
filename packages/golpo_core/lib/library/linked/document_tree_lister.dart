/// Lists a granted document tree as a [DirectoryLister] (add-library L8).
library;

import '../import/directory_lister.dart';
import '../import/folder_plan.dart';
import '../import/import_file_system.dart';
import 'document_access.dart';

/// A [DirectoryLister] over [DocumentAccess.listTree].
///
/// The "path" of a directory is the tree URI for the tree's root and
/// `<tree URI>/<relative path>` below it (`<tree>/Disc 1`), which is what
/// `scanFolder` builds by joining names; [entryAt] maps such a path back to
/// the document. The tree is listed once, on the first call, and kept.
final class DocumentTreeLister implements DirectoryLister {
  DocumentTreeLister(
    this._access,
    this.treeUri, {
    this.limits = const FolderImportLimits(),
  });

  final DocumentAccess _access;

  /// The granted tree.
  final String treeUri;

  /// Bounds passed to `listTree`.
  final FolderImportLimits limits;

  Map<String, DocumentEntry>? _byPath;
  Map<String, List<DocumentEntry>>? _children;

  Future<void> _load() async {
    if (_byPath != null) return;
    final List<DocumentEntry> entries;
    try {
      entries = await _access.listTree(treeUri, limits: limits);
    } on DocumentException catch (e) {
      throw ImportIoException(switch (e.kind) {
        DocumentErrorKind.notFound ||
        DocumentErrorKind.revoked => ImportIoErrorKind.notFound,
        DocumentErrorKind.limitExceeded => ImportIoErrorKind.limitExceeded,
        _ => ImportIoErrorKind.other,
      }, e.message);
    }
    final byPath = <String, DocumentEntry>{};
    final children = <String, List<DocumentEntry>>{};
    for (final e in entries) {
      final rel = _clean(e.relativePath);
      if (rel.isEmpty) continue;
      byPath[rel] = e;
      final slash = rel.lastIndexOf('/');
      (children[slash < 0 ? '' : rel.substring(0, slash)] ??= []).add(e);
    }
    _byPath = byPath;
    _children = children;
  }

  String _clean(String s) => s.split('/').where((p) => p.isNotEmpty).join('/');

  /// The relative path of [path] below the tree, or null when [path] is not
  /// inside it.
  String? _relative(String path) {
    if (path == treeUri) return '';
    final prefix = treeUri.endsWith('/') ? treeUri : '$treeUri/';
    if (!path.startsWith(prefix)) return null;
    return _clean(path.substring(prefix.length));
  }

  @override
  Future<List<DirectoryEntry>> listEntries(String path) async {
    final rel = _relative(path);
    if (rel == null) {
      throw const ImportIoException(
        ImportIoErrorKind.notFound,
        'Not inside the folder.',
      );
    }
    await _load();
    if (rel.isNotEmpty && _byPath![rel]?.isDirectory != true) {
      throw const ImportIoException(
        ImportIoErrorKind.notFound,
        'Not a folder.',
      );
    }
    return [
      for (final e in _children![rel] ?? const <DocumentEntry>[])
        DirectoryEntry(
          name: e.displayName,
          kind: e.isDirectory
              ? DirectoryEntryKind.directory
              : DirectoryEntryKind.file,
          sizeBytes: e.sizeBytes ?? 0,
        ),
    ];
  }

  /// The document a scanned file path (`<tree>/Disc 1/01.mp3`) stands for,
  /// or null. Call after a scan.
  DocumentEntry? entryAt(String path) {
    final rel = _relative(path);
    return rel == null ? null : _byPath?[rel];
  }
}
