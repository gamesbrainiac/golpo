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

  /// Contents of files that have some (picked files, copies); a file without
  /// an entry here counts as one byte long and reads as empty.
  final Map<String, Uint8List> data = {};

  /// Called after a rename succeeded, with both paths.
  void Function(String from, String to)? onRename;

  /// Adds the file [path] holding [bytes].
  void addFileWithBytes(String path, List<int> bytes) {
    files.add(path);
    data[path] = Uint8List.fromList(bytes);
  }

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
      return ImportEntryInfo(isFile: true, sizeBytes: data[path]?.length ?? 1);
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
    data.removeWhere((f, _) => f == path || f.startsWith('$path/'));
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
    final bytes = BytesBuilder(copy: false);
    return _CollectingWriter(bytes, () => data[path] = bytes.takeBytes());
  }

  @override
  Future<String> resolveLinks(String path) async => path;

  @override
  Future<ChunkReader> openRead(String path) async {
    if (!files.contains(path)) {
      throw ImportIoException(ImportIoErrorKind.notFound, path);
    }
    return _BytesReader(data[path] ?? Uint8List(0));
  }

  @override
  Future<void> rename(String from, String to) async {
    if (!files.remove(from)) {
      throw ImportIoException(ImportIoErrorKind.notFound, from);
    }
    files.add(to);
    final bytes = data.remove(from);
    if (bytes != null) data[to] = bytes;
    onRename?.call(from, to);
  }
}

final class _CollectingWriter implements ChunkWriter {
  _CollectingWriter(this._bytes, this._onClose);

  final BytesBuilder _bytes;
  final void Function() _onClose;

  @override
  Future<void> write(Uint8List buffer, int length) async =>
      _bytes.add(Uint8List.sublistView(buffer, 0, length));

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async => _onClose();
}

final class _BytesReader implements ChunkReader {
  _BytesReader(this._bytes);

  final Uint8List _bytes;
  int _position = 0;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    final n = (_bytes.length - _position).clamp(0, length);
    buffer.setRange(0, n, _bytes, _position);
    _position += n;
    return n;
  }

  @override
  Future<void> setPosition(int position) async => _position = position;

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
