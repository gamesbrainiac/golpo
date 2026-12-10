import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

/// An in-memory [ImportFileSystem] for the delete flow: real file I/O never
/// completes inside `testWidgets`. Holds a set of file paths; a directory
/// exists while a file lies below it.
final class TestFileSystem implements ImportFileSystem {
  /// Absolute paths of the files that exist.
  final Set<String> files = {};

  /// Absolute paths of directories that were created explicitly.
  final Set<String> directories = {};

  /// Paths passed to [delete], in order.
  final List<String> deleted = [];

  /// A delete of a path containing one of these fails (permission denied).
  final Set<String> failDeleteContaining = {};

  /// Called at the start of every delete, before it can fail.
  void Function(String path)? onDelete;

  /// Adds the files [paths].
  void addFiles(Iterable<String> paths) => files.addAll(paths);

  bool _isDirectory(String path) =>
      directories.contains(path) || files.any((f) => f.startsWith('$path/'));

  @override
  Future<ImportEntryInfo?> stat(String path) async {
    if (files.contains(path)) {
      return const ImportEntryInfo(isFile: true, sizeBytes: 1);
    }
    if (_isDirectory(path)) {
      return const ImportEntryInfo(isFile: false, sizeBytes: 0);
    }
    return null;
  }

  @override
  Future<void> delete(String path) async {
    onDelete?.call(path);
    deleted.add(path);
    for (final needle in failDeleteContaining) {
      if (path.contains(needle)) {
        throw ImportIoException(
          ImportIoErrorKind.permissionDenied,
          'Cannot delete $path',
        );
      }
    }
    files.removeWhere((f) => f == path || f.startsWith('$path/'));
    directories.removeWhere((d) => d == path || d.startsWith('$path/'));
  }

  @override
  Future<List<String>> list(String path) async => {
    for (final p in [...files, ...directories])
      if (p.startsWith('$path/')) p.substring(path.length + 1).split('/').first,
  }.toList()..sort();

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) async {
    directories.add(path);
  }

  @override
  Future<ChunkWriter> createWrite(String path) async {
    if (!files.add(path)) {
      throw ImportIoException(ImportIoErrorKind.alreadyExists, path);
    }
    return _NoopWriter();
  }

  @override
  Future<String> resolveLinks(String path) async => path;

  @override
  Future<ChunkReader> openRead(String path) =>
      throw UnimplementedError('openRead');

  @override
  Future<void> rename(String from, String to) =>
      throw UnimplementedError('rename');
}

final class _NoopWriter implements ChunkWriter {
  @override
  Future<void> write(Uint8List buffer, int length) async {}

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}
}

TestFileSystem? _fileSystem;

/// The in-memory file system of the running test.
TestFileSystem get testFileSystem {
  if (_fileSystem == null) {
    _fileSystem = TestFileSystem();
    addTearDown(() => _fileSystem = null);
  }
  return _fileSystem!;
}
