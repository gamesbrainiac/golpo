/// Test file systems for the import pipeline: an in-memory one that can hold
/// multi-gigabyte generated files without storing their bytes, and a
/// decorator that injects faults and pauses into any file system.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

/// An in-memory [ImportFileSystem] on `/`-separated absolute paths.
///
/// Files are either small byte arrays ([addFile]) or generated files of any
/// size ([addGeneratedFile]) whose bytes are zeros made on demand. Written
/// files keep only their length, so copying gigabytes stores nothing. Every
/// read and write is measured so tests can prove the copy is memory bounded.
final class MemoryImportFileSystem implements ImportFileSystem {
  MemoryImportFileSystem({this.capacityBytes}) {
    _dirs.add('/');
  }

  /// Free space for written files; writing past it fails with
  /// [ImportIoErrorKind.storageFull]. Unlimited when null.
  int? capacityBytes;

  final Map<String, _MemFile> _files = {};
  final Set<String> _dirs = {};
  int _used = 0;

  /// Every distinct buffer passed to a read, by identity.
  final Set<Uint8List> readBuffers = Set.identity();

  /// Every distinct buffer passed to a write, by identity.
  final Set<Uint8List> writeBuffers = Set.identity();

  /// Total bytes of every distinct read and write buffer the pipeline ever
  /// handed to this file system: an upper bound on what it holds buffered at
  /// once, independent of the process's memory.
  int get totalBufferedBytes =>
      {...readBuffers, ...writeBuffers}.fold(0, (sum, b) => sum + b.length);

  /// The largest read request, in bytes.
  int maxReadRequest = 0;

  /// The largest single write, in bytes.
  int maxWriteLength = 0;

  /// Number of writes.
  int writeCalls = 0;

  /// Bytes read from each path.
  final Map<String, int> bytesRead = {};

  /// Adds a file holding [bytes] (parents are created).
  void addFile(String path, List<int> bytes) {
    _mkdirs(_parent(path));
    _files[path] = _MemFile(Uint8List.fromList(bytes), bytes.length);
  }

  /// Adds a file of [length] zero bytes that are never stored.
  void addGeneratedFile(String path, int length) {
    _mkdirs(_parent(path));
    _files[path] = _MemFile(null, length);
  }

  /// Every file path below [dir].
  List<String> filesUnder(String dir) => [
    for (final p in _files.keys)
      if (p.startsWith('$dir/')) p,
  ]..sort();

  /// Every directory path below [dir].
  List<String> directoriesUnder(String dir) => [
    for (final p in _dirs)
      if (p.startsWith('$dir/')) p,
  ]..sort();

  /// The length of the file at [path], or null.
  int? lengthOf(String path) => _files[path]?.length;

  /// Bytes held by written files.
  int get usedBytes => _used;

  static String _parent(String path) {
    final i = path.lastIndexOf('/');
    return i <= 0 ? '/' : path.substring(0, i);
  }

  void _mkdirs(String dir) {
    for (var d = dir; !_dirs.contains(d); d = _parent(d)) {
      _dirs.add(d);
    }
  }

  @override
  Future<ImportEntryInfo?> stat(String path) async {
    final f = _files[path];
    if (f != null) return ImportEntryInfo(isFile: true, sizeBytes: f.length);
    if (_dirs.contains(path)) {
      return const ImportEntryInfo(isFile: false, sizeBytes: 0);
    }
    return null;
  }

  @override
  Future<ChunkReader> openRead(String path) async {
    final f = _files[path];
    if (f == null) {
      throw ImportIoException(ImportIoErrorKind.notFound, '$path is missing');
    }
    return _MemReader(this, path, f);
  }

  @override
  Future<ChunkWriter> createWrite(String path) async {
    if (_files.containsKey(path) || _dirs.contains(path)) {
      throw ImportIoException(ImportIoErrorKind.alreadyExists, path);
    }
    if (!_dirs.contains(_parent(path))) {
      throw ImportIoException(ImportIoErrorKind.notFound, _parent(path));
    }
    final f = _MemFile(null, 0, written: true);
    _files[path] = f;
    return _MemWriter(this, f);
  }

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) async {
    if (recursive) {
      if (_files.containsKey(path)) {
        throw ImportIoException(ImportIoErrorKind.alreadyExists, path);
      }
      _mkdirs(path);
      return;
    }
    if (_dirs.contains(path) || _files.containsKey(path)) {
      throw ImportIoException(ImportIoErrorKind.alreadyExists, path);
    }
    if (!_dirs.contains(_parent(path))) {
      throw ImportIoException(ImportIoErrorKind.notFound, _parent(path));
    }
    _dirs.add(path);
  }

  @override
  Future<void> rename(String from, String to) async {
    final f = _files.remove(from);
    if (f == null) {
      throw ImportIoException(ImportIoErrorKind.notFound, from);
    }
    _files[to] = f;
  }

  @override
  Future<void> delete(String path) async {
    final f = _files.remove(path);
    if (f != null) {
      if (f.written) _used -= f.length;
      return;
    }
    if (!_dirs.contains(path)) return;
    for (final p in filesUnder(path)) {
      await delete(p);
    }
    _dirs.removeWhere((d) => d == path || d.startsWith('$path/'));
  }

  @override
  Future<List<String>> list(String path) async {
    final prefix = path == '/' ? '/' : '$path/';
    final names = <String>{};
    for (final p in [..._files.keys, ..._dirs]) {
      if (p.startsWith(prefix) && p != path) {
        final rest = p.substring(prefix.length);
        if (rest.isNotEmpty && !rest.contains('/')) names.add(rest);
      }
    }
    return names.toList()..sort();
  }

  @override
  Future<String> resolveLinks(String path) async => path;
}

final class _MemFile {
  _MemFile(this.data, this.length, {this.written = false});
  final Uint8List? data;
  int length;
  final bool written;
}

final class _MemReader implements ChunkReader {
  _MemReader(this._fs, this._path, this._file);
  final MemoryImportFileSystem _fs;
  final String _path;
  final _MemFile _file;
  int _position = 0;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    _fs.readBuffers.add(buffer);
    _fs.maxReadRequest = max(_fs.maxReadRequest, length);
    final n = max(0, min(length, _file.length - _position));
    final data = _file.data;
    if (data != null) {
      buffer.setRange(0, n, data, _position);
    } else {
      buffer.fillRange(0, n, 0);
    }
    _position += n;
    _fs.bytesRead[_path] = (_fs.bytesRead[_path] ?? 0) + n;
    return n;
  }

  @override
  Future<void> setPosition(int position) async => _position = position;

  @override
  Future<void> close() async {}
}

final class _MemWriter implements ChunkWriter {
  _MemWriter(this._fs, this._file);
  final MemoryImportFileSystem _fs;
  final _MemFile _file;

  @override
  Future<void> write(Uint8List buffer, int length) async {
    final cap = _fs.capacityBytes;
    if (cap != null && _fs._used + length > cap) {
      throw const ImportIoException(
        ImportIoErrorKind.storageFull,
        'No space left on device',
      );
    }
    _fs.writeBuffers.add(buffer);
    _fs.maxWriteLength = max(_fs.maxWriteLength, length);
    _fs.writeCalls++;
    _file.length += length;
    _fs._used += length;
  }

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}
}

/// Called before a read of chunk [chunk] (zero-based, counted per opened
/// reader) of [path]; may throw or wait.
typedef BeforeRead = FutureOr<void> Function(String path, int chunk);

/// Called before writing [length] bytes to [path] after [written] bytes.
typedef BeforeWrite = FutureOr<void> Function(
  String path,
  int written,
  int length,
);

/// Wraps an [ImportFileSystem] and injects faults or pauses.
final class HookedFileSystem implements ImportFileSystem {
  HookedFileSystem(
    this.inner, {
    this.beforeRead,
    this.beforeWrite,
    this.beforeRename,
    this.beforeCreateWrite,
  });

  /// The wrapped file system.
  final ImportFileSystem inner;

  BeforeRead? beforeRead;
  BeforeWrite? beforeWrite;
  FutureOr<void> Function(String from, String to)? beforeRename;
  FutureOr<void> Function(String path)? beforeCreateWrite;

  /// Paths opened for reading, in order.
  final List<String> opened = [];

  /// How many times a writer was flushed (fsynced).
  int flushCount = 0;

  @override
  Future<ImportEntryInfo?> stat(String path) => inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) async {
    opened.add(path);
    return _HookedReader(this, path, await inner.openRead(path));
  }

  @override
  Future<ChunkWriter> createWrite(String path) async {
    await beforeCreateWrite?.call(path);
    return _HookedWriter(this, path, await inner.createWrite(path));
  }

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) async {
    await beforeRename?.call(from, to);
    await inner.rename(from, to);
  }

  @override
  Future<void> delete(String path) => inner.delete(path);

  @override
  Future<List<String>> list(String path) => inner.list(path);

  @override
  Future<String> resolveLinks(String path) => inner.resolveLinks(path);
}

final class _HookedReader implements ChunkReader {
  _HookedReader(this._fs, this._path, this._inner);
  final HookedFileSystem _fs;
  final String _path;
  final ChunkReader _inner;
  int _chunk = 0;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    await _fs.beforeRead?.call(_path, _chunk++);
    return _inner.readInto(buffer, length);
  }

  @override
  Future<void> setPosition(int position) => _inner.setPosition(position);

  @override
  Future<void> close() => _inner.close();
}

final class _HookedWriter implements ChunkWriter {
  _HookedWriter(this._fs, this._path, this._inner);
  final HookedFileSystem _fs;
  final String _path;
  final ChunkWriter _inner;
  int _written = 0;

  @override
  Future<void> write(Uint8List buffer, int length) async {
    await _fs.beforeWrite?.call(_path, _written, length);
    await _inner.write(buffer, length);
    _written += length;
  }

  @override
  Future<void> flush() {
    _fs.flushCount++;
    return _inner.flush();
  }

  @override
  Future<void> close() => _inner.close();
}
