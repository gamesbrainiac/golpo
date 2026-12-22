/// A [MemoryImportFileSystem] with symbolic links and failing deletes, for
/// the downloads cleanup tests.
library;

import 'package:golpo_core/golpo_core.dart';

import 'import_test_file_systems.dart';

/// A [MemoryImportFileSystem] with symbolic links: a link path resolves to
/// its target, shows up in listings, and a delete that goes THROUGH a link
/// reaches the target like on a real disk (deleting the link itself only
/// removes the link).
final class LinkingFileSystem implements ImportFileSystem {
  LinkingFileSystem(this.inner);

  final MemoryImportFileSystem inner;
  final Map<String, String> links = {};
  final List<String> deleted = [];
  final Set<String> failing = {};

  String realPath(String path) {
    for (final e in links.entries) {
      if (path == e.key) return e.value;
      if (path.startsWith('${e.key}/')) {
        return '${e.value}${path.substring(e.key.length)}';
      }
    }
    return path;
  }

  @override
  Future<ImportEntryInfo?> stat(String path) => inner.stat(realPath(path));

  @override
  Future<ChunkReader> openRead(String path) => inner.openRead(realPath(path));

  @override
  Future<ChunkWriter> createWrite(String path) =>
      inner.createWrite(realPath(path));

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(realPath(path), recursive: recursive);

  @override
  Future<void> rename(String from, String to) =>
      inner.rename(realPath(from), realPath(to));

  @override
  Future<void> delete(String path) async {
    if (failing.contains(path)) {
      throw const ImportIoException(ImportIoErrorKind.other, 'cannot delete');
    }
    deleted.add(path);
    if (links.containsKey(path)) {
      links.remove(path);
      return;
    }
    await inner.delete(realPath(path));
  }

  @override
  Future<List<String>> list(String path) async => [
    ...await inner.list(realPath(path)),
    for (final l in links.keys)
      if (l.substring(0, l.lastIndexOf('/')) == path)
        l.substring(l.lastIndexOf('/') + 1),
  ];

  @override
  Future<String> resolveLinks(String path) async => realPath(path);
}
