/// [ImportFileSystem] on `dart:io`.
library;

import 'dart:io';
import 'dart:typed_data';

import '../directory_lister.dart';
import '../import_file_system.dart';

/// [ImportFileSystem] backed by `dart:io`, mapping OS errors to
/// [ImportIoErrorKind]s.
final class IoImportFileSystem implements ImportFileSystem, DirectoryLister {
  const IoImportFileSystem();

  @override
  Future<ImportEntryInfo?> stat(String path) => _guard(path, () async {
    final s = await FileStat.stat(path);
    return switch (s.type) {
      FileSystemEntityType.notFound => null,
      FileSystemEntityType.file => ImportEntryInfo(
        isFile: true,
        sizeBytes: s.size,
      ),
      _ => const ImportEntryInfo(isFile: false, sizeBytes: 0),
    };
  });

  @override
  Future<ChunkReader> openRead(String path) => _guard(path, () async {
    return _IoReader(path, await File(path).open());
  });

  @override
  Future<ChunkWriter> createWrite(String path) => _guard(path, () async {
    final file = File(path);
    await file.create(exclusive: true);
    return _IoWriter(path, await file.open(mode: FileMode.writeOnly));
  });

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      _guard(path, () async {
        if (!recursive &&
            await FileSystemEntity.type(path, followLinks: false) !=
                FileSystemEntityType.notFound) {
          throw ImportIoException(
            ImportIoErrorKind.alreadyExists,
            '$path already exists.',
          );
        }
        await Directory(path).create(recursive: recursive);
      });

  @override
  Future<void> rename(String from, String to) =>
      _guard(from, () => File(from).rename(to));

  @override
  Future<void> delete(String path) => _guard(path, () async {
    final type = await FileSystemEntity.type(path, followLinks: false);
    switch (type) {
      case FileSystemEntityType.notFound:
        return;
      case FileSystemEntityType.directory:
        await Directory(path).delete(recursive: true);
      default:
        await File(path).delete();
    }
  });

  @override
  Future<List<String>> list(String path) => _guard(path, () async {
    final dir = Directory(path);
    if (!await dir.exists()) return const <String>[];
    return [
      await for (final e in dir.list(followLinks: false))
        e.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
    ];
  });

  @override
  Future<List<DirectoryEntry>> listEntries(String path) =>
      _guard(path, () async {
        final dir = Directory(path);
        if (!await dir.exists()) {
          throw ImportIoException(
            ImportIoErrorKind.notFound,
            '$path is not a directory.',
          );
        }
        final entries = <DirectoryEntry>[];
        await for (final e in dir.list(followLinks: false)) {
          final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
          switch (e) {
            case Link():
              entries.add(
                DirectoryEntry(name: name, kind: DirectoryEntryKind.symlink),
              );
            case Directory():
              entries.add(
                DirectoryEntry(name: name, kind: DirectoryEntryKind.directory),
              );
            case File():
              final stat = await FileStat.stat(e.path);
              entries.add(
                DirectoryEntry(
                  name: name,
                  kind: DirectoryEntryKind.file,
                  sizeBytes: stat.size,
                ),
              );
            default:
              entries.add(
                DirectoryEntry(name: name, kind: DirectoryEntryKind.other),
              );
          }
        }
        return entries;
      });

  @override
  Future<String> resolveLinks(String path) =>
      _guard(path, () => Directory(path).resolveSymbolicLinks());
}

final class _IoReader implements ChunkReader {
  _IoReader(this._path, this._file);

  final String _path;
  final RandomAccessFile _file;

  @override
  Future<int> readInto(Uint8List buffer, int length) =>
      _guard(_path, () => _file.readInto(buffer, 0, length));

  @override
  Future<void> setPosition(int position) =>
      _guard(_path, () => _file.setPosition(position));

  @override
  Future<void> close() => _guard(_path, _file.close);
}

final class _IoWriter implements ChunkWriter {
  _IoWriter(this._path, this._file);

  final String _path;
  final RandomAccessFile _file;

  @override
  Future<void> write(Uint8List buffer, int length) =>
      _guard(_path, () => _file.writeFrom(buffer, 0, length));

  /// `RandomAccessFile.flush` fsyncs the file.
  @override
  Future<void> flush() => _guard(_path, _file.flush);

  @override
  Future<void> close() => _guard(_path, _file.close);
}

Future<T> _guard<T>(String path, Future<T> Function() action) async {
  try {
    return await action();
  } on FileSystemException catch (e) {
    throw ImportIoException(
      importIoErrorKindOf(e.osError),
      '${e.message}: $path${e.osError == null ? '' : ' (${e.osError})'}',
    );
  }
}

/// Maps an OS error to an [ImportIoErrorKind] (POSIX errno on Linux, Android,
/// macOS and iOS; Win32 codes on Windows).
ImportIoErrorKind importIoErrorKindOf(OSError? error) {
  final code = error?.errorCode;
  if (code == null) return ImportIoErrorKind.other;
  if (Platform.isWindows) {
    return switch (code) {
      2 || 3 => ImportIoErrorKind.notFound,
      5 || 32 => ImportIoErrorKind.permissionDenied,
      39 || 112 => ImportIoErrorKind.storageFull,
      80 || 183 => ImportIoErrorKind.alreadyExists,
      _ => ImportIoErrorKind.other,
    };
  }
  final quota = Platform.isLinux || Platform.isAndroid ? 122 : 69;
  return switch (code) {
    2 => ImportIoErrorKind.notFound,
    1 || 13 => ImportIoErrorKind.permissionDenied,
    17 => ImportIoErrorKind.alreadyExists,
    28 => ImportIoErrorKind.storageFull,
    _ when code == quota => ImportIoErrorKind.storageFull,
    _ => ImportIoErrorKind.other,
  };
}
