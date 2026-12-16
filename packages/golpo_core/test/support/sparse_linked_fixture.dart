/// A 1 GB m4b built as a sparse file, a [DocumentAccess] that hands out its
/// real descriptor, and a counting [FdSyscalls] (add-library design L10, task
/// 2.29): the bound "a linked import reads under 32 MB and writes no audio"
/// is measured on real `pread` calls, not on a fake serving bytes from memory.
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';

/// Size of the fixture: the 1 GB of the spec.
const int sparseFixtureBytes = 1 << 30;

/// Bytes the fixture may really occupy on disk (head and tail only).
const int sparseFixtureMaxAllocated = 4 * 1024 * 1024;

/// Writes [source] (an m4b whose `mdat` comes before its `moov`) to
/// [target] with a hole of zeros inserted between them, so the file is
/// [sparseFixtureBytes] long but only the head and the `moov` tail are
/// allocated. The `mdat` size is raised to cover the hole; chunk offsets
/// stay valid because the sample data does not move.
///
/// Throws [StateError] when the file system did not keep the hole (it would
/// have written a gigabyte of zeros), after deleting the file.
void writeSparseM4b(String source, String target) {
  final bytes = File(source).readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  var offset = 0;
  int? mdatAt;
  int? mdatEnd;
  while (offset + 8 <= bytes.length) {
    final size = data.getUint32(offset);
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    if (size < 8) throw StateError('unsupported box $type of size $size');
    if (type == 'mdat') {
      mdatAt = offset;
      mdatEnd = offset + size;
    }
    if (type == 'moov') {
      if (mdatEnd == null || mdatEnd > offset) {
        throw StateError('the fixture needs its mdat before its moov');
      }
    }
    offset += size;
  }
  if (mdatAt == null || mdatEnd == null) throw StateError('no mdat box');
  final hole = sparseFixtureBytes - bytes.length;
  final file = File(target).openSync(mode: FileMode.write);
  try {
    final head = Uint8List.fromList(bytes.sublist(0, mdatEnd));
    ByteData.sublistView(head).setUint32(mdatAt, data.getUint32(mdatAt) + hole);
    file
      ..writeFromSync(head)
      ..setPositionSync(mdatEnd + hole)
      ..writeFromSync(bytes, mdatEnd);
  } finally {
    file.closeSync();
  }
  if (File(target).lengthSync() != sparseFixtureBytes) {
    throw StateError('the sparse fixture has the wrong length');
  }
  final allocated = allocatedBytes(target);
  if (allocated > sparseFixtureMaxAllocated) {
    File(target).deleteSync();
    throw StateError(
      'this file system does not keep holes: $allocated bytes allocated for '
      'a sparse file (limit $sparseFixtureMaxAllocated)',
    );
  }
}

/// Bytes really allocated to [path] (`stat` blocks of 512 bytes).
int allocatedBytes(String path) {
  final result = Platform.isMacOS
      ? Process.runSync('stat', ['-f', '%b', path])
      : Process.runSync('stat', ['-c', '%b', path]);
  if (result.exitCode != 0) throw StateError('stat failed: ${result.stderr}');
  return int.parse((result.stdout as String).trim()) * 512;
}

/// Total size of the files under [root].
int bytesUnder(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return 0;
  return [
    for (final e in dir.listSync(recursive: true))
      if (e is File) e.lengthSync(),
  ].fold(0, (a, b) => a + b);
}

/// The real syscalls with every `pread` counted.
final class CountingFdSyscalls implements FdSyscalls {
  final LibcFdSyscalls _real = LibcFdSyscalls.instance;

  /// Bytes the file system returned to readers.
  int bytesRead = 0;

  /// Number of `pread` calls.
  int calls = 0;

  @override
  int pread(int fd, Pointer<Uint8> buffer, int count, int offset) {
    final n = _real.pread(fd, buffer, count, offset);
    calls++;
    if (n > 0) bytesRead += n;
    return n;
  }

  @override
  int get errno => _real.errno;

  @override
  int close(int fd) => _real.close(fd);

  @override
  Pointer<Uint8> allocate(int size) => _real.allocate(size);

  @override
  void free(Pointer<Uint8> pointer) => _real.free(pointer);

  @override
  Pointer<NativeFinalizerFunction> get freeFunction => _real.freeFunction;
}

typedef _OpenC = Int Function(Pointer<Uint8>, Int);
typedef _OpenDart = int Function(Pointer<Uint8>, int);
typedef _CloseC = Int Function(Int);
typedef _CloseDart = int Function(int);

final _libc = DynamicLibrary.process();
final _open = _libc.lookupFunction<_OpenC, _OpenDart>('open');
final _closeFd = _libc.lookupFunction<_CloseC, _CloseDart>('close');

/// A [DocumentAccess] over one real file: `open` returns a real descriptor,
/// as the Android channel does.
final class FileDocumentAccess implements DocumentAccess {
  FileDocumentAccess(this.uri, this.path);

  final String uri;
  final String path;
  final Map<int, int> openFds = {};
  int _next = 1;

  @override
  Future<List<DocumentGrant>> persistedGrants() async => [DocumentGrant(uri)];

  @override
  Future<void> takeGrant(String uri) async {}

  @override
  Future<void> releaseGrant(String uri) async {}

  @override
  Future<List<DocumentStat>> stat(List<String> uris) async => [
    for (final u in uris)
      DocumentStat.ok(
        uri: u,
        displayName: path.split('/').last,
        sizeBytes: File(path).lengthSync(),
      ),
  ];

  @override
  Future<List<DocumentEntry>> listTree(
    String treeUri, {
    FolderImportLimits limits = const FolderImportLimits(),
  }) => throw UnimplementedError();

  @override
  Future<OpenedDocument> open(String uri) async {
    final sys = LibcFdSyscalls.instance;
    final bytes = Uint8List.fromList([...path.codeUnits, 0]);
    final cPath = sys.allocate(bytes.length);
    final int fd;
    try {
      cPath.asTypedList(bytes.length).setAll(0, bytes);
      fd = _open(cPath, 0);
    } finally {
      sys.free(cPath);
    }
    if (fd < 0) throw const DocumentException(DocumentErrorKind.other);
    final handle = _next++;
    openFds[handle] = fd;
    return OpenedDocument(
      handle: handle,
      fd: fd,
      sizeBytes: File(path).lengthSync(),
    );
  }

  @override
  Future<DocumentByteStream> openStream(String uri) =>
      throw UnimplementedError();

  @override
  Future<void> close(int handle) async {
    final fd = openFds.remove(handle);
    if (fd != null) _closeFd(fd);
  }
}
