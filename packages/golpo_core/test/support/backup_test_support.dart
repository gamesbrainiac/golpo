/// Test doubles and a zip reader for the backup export tests and steps.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import 'import_test_file_systems.dart';

/// A destination file system that keeps written bytes (optionally), enforces
/// a capacity, and records the largest write.
final class CaptureFileSystem implements ImportFileSystem {
  CaptureFileSystem({this.capacityBytes, this.keepBytes = true});

  /// Total bytes the file system accepts; unlimited when null.
  final int? capacityBytes;

  /// Whether to keep file contents (turn off for very large exports).
  final bool keepBytes;

  final Map<String, BytesBuilder> _data = {};
  final Map<String, int> _sizes = {};

  /// The largest single write seen, in bytes.
  int maxWrite = 0;

  /// Fails every rename when set.
  bool failRename = false;

  /// Paths of existing files.
  List<String> get files => _sizes.keys.toList()..sort();

  /// The content of [path].
  Uint8List bytesOf(String path) => _data[path]!.toBytes();

  /// The size of [path], or null.
  int? sizeOf(String path) => _sizes[path];

  int get _used => _sizes.values.fold(0, (a, b) => a + b);

  @override
  Future<ImportEntryInfo?> stat(String path) async {
    final s = _sizes[path];
    return s == null ? null : ImportEntryInfo(isFile: true, sizeBytes: s);
  }

  @override
  Future<ChunkReader> openRead(String path) =>
      throw UnsupportedError('openRead');

  @override
  Future<ChunkWriter> createWrite(String path) async {
    if (_sizes.containsKey(path)) {
      throw ImportIoException(ImportIoErrorKind.alreadyExists, path);
    }
    _sizes[path] = 0;
    _data[path] = BytesBuilder(copy: false);
    return _CaptureWriter(this, path);
  }

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) async {}

  @override
  Future<void> rename(String from, String to) async {
    if (failRename) {
      throw const ImportIoException(ImportIoErrorKind.other, 'rename failed');
    }
    _sizes[to] = _sizes.remove(from)!;
    _data[to] = _data.remove(from)!;
  }

  @override
  Future<void> delete(String path) async {
    _sizes.remove(path);
    _data.remove(path);
  }

  @override
  Future<List<String>> list(String path) async => files;

  @override
  Future<String> resolveLinks(String path) async => path;
}

final class _CaptureWriter implements ChunkWriter {
  _CaptureWriter(this._fs, this._path);
  final CaptureFileSystem _fs;
  final String _path;

  @override
  Future<void> write(Uint8List buffer, int length) async {
    final cap = _fs.capacityBytes;
    if (cap != null && _fs._used + length > cap) {
      throw const ImportIoException(
        ImportIoErrorKind.storageFull,
        'No space left on device',
      );
    }
    _fs.maxWrite = max(_fs.maxWrite, length);
    _fs._sizes[_path] = _fs._sizes[_path]! + length;
    if (_fs.keepBytes) {
      _fs._data[_path]!.add(Uint8List.fromList(buffer.sublist(0, length)));
    }
  }

  @override
  Future<void> flush() async {}

  @override
  Future<void> close() async {}
}

/// A library of folders and books built from lists, or generated on demand.
/// Only the calls the exporter makes are supported.
final class FakeLibrary implements LibraryRepository {
  FakeLibrary(this.children, [Map<String, BookDetails>? details])
    : details = details ?? {};

  /// Children by parent id (`null` for the root), in display order.
  final Map<String?, List<LibraryItem>> children;

  /// Files and chapters by book id.
  final Map<String, BookDetails> details;

  /// Generates [folders] folders with [perFolder] books each, with details
  /// made when asked.
  factory FakeLibrary.generated({
    required int folders,
    required int perFolder,
  }) {
    final epoch = DateTime.utc(2026);
    final lib = _GeneratedLibrary(folders, perFolder, epoch);
    return lib;
  }

  @override
  Future<List<LibraryItem>> listChildren(String? parentId) async =>
      children[parentId] ?? const [];

  @override
  Future<BookDetails?> getBook(String id) async => details[id];

  @override
  Future<BookMetadata?> getMetadata(String bookId) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

final class _GeneratedLibrary extends FakeLibrary {
  _GeneratedLibrary(this.folders, this.perFolder, this.epoch) : super({});

  final int folders;
  final int perFolder;
  final DateTime epoch;

  @override
  Future<List<LibraryItem>> listChildren(String? parentId) async {
    if (parentId == null) {
      return [
        for (var f = 0; f < folders; f++)
          LibraryFolder(
            id: 'folder-$f',
            parentId: null,
            sortOrder: f,
            title: 'Folder $f',
            addedAt: epoch,
          ),
      ];
    }
    final f = parentId.substring('folder-'.length);
    return [
      for (var b = 0; b < perFolder; b++)
        LibraryBook(
          id: 'book-$f-$b',
          parentId: parentId,
          sortOrder: b,
          title: 'Book $f/$b with a reasonably long title',
          addedAt: epoch,
          author: 'Author $b',
          contentHash: 'hash-$f-$b',
        ),
    ];
  }

  @override
  Future<BookDetails?> getBook(String id) async => BookDetails(
    book: LibraryBook(
      id: id,
      parentId: null,
      sortOrder: 0,
      title: id,
      addedAt: epoch,
    ),
    files: [
      for (var i = 0; i < 3; i++)
        BookFile(
          id: '$id-file-$i',
          index: i,
          relativePath: 'part$i.mp3',
          durationMs: 3600000,
          sizeBytes: 50000000,
        ),
    ],
    chapters: [
      for (var i = 0; i < 2; i++)
        BookChapter(
          id: '$id-ch-$i',
          index: i,
          title: 'Chapter $i',
          startMs: i * 1000,
          endMs: i * 1000 + 999,
        ),
    ],
  );
}

/// Progress by book id; `failing` makes every read throw.
final class FakeProgress implements ProgressStore {
  FakeProgress([this.values = const {}, this.failing = false]);

  final Map<String, BookProgress> values;
  final bool failing;

  /// Whether [flush] was called.
  bool flushed = false;

  @override
  Future<BookProgress?> getProgress(String bookId) async {
    if (failing) throw StateError('progress unavailable');
    return values[bookId];
  }

  @override
  Future<List<PlayedSpan>> playedSpans(String bookId) async => const [];

  @override
  Future<bool?> heardBefore(String bookId) async => null;

  @override
  Future<void> flush() async => flushed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// Settings from a map.
final class FakeSettings implements SettingsStore {
  FakeSettings(this.values);

  final Map<String, String> values;

  @override
  Future<Map<String, String>> readAll() async => Map.of(values);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

/// An entry read back from an archive.
final class ReadZipEntry {
  ReadZipEntry(this.name, this.method, this.crc, this._raw, this.size);

  final String name;
  final int method;
  final int crc;
  final int size;
  final Uint8List _raw;

  /// The uncompressed bytes.
  Uint8List get bytes => method == 0
      ? _raw
      : Uint8List.fromList(ZLibDecoder(raw: true).convert(_raw));

  /// The bytes as UTF-8 text.
  String get text => utf8.decode(bytes);

  /// The bytes parsed as JSON.
  Object? get json => jsonDecode(text);
}

/// Reads an archive through its central directory.
Map<String, ReadZipEntry> readZip(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  var end = zip.length - 22;
  while (end >= 0 && data.getUint32(end, Endian.little) != 0x06054b50) {
    end--;
  }
  if (end < 0) throw const FormatException('No end of central directory');
  var count = data.getUint16(end + 10, Endian.little);
  var cdOffset = data.getUint32(end + 16, Endian.little);
  if (count == 0xFFFF || cdOffset == 0xFFFFFFFF) {
    final locator = end - 20;
    expectSig(data, locator, 0x07064b50);
    final eocd64 = data.getUint64(locator + 8, Endian.little);
    expectSig(data, eocd64, 0x06064b50);
    count = data.getUint64(eocd64 + 32, Endian.little);
    cdOffset = data.getUint64(eocd64 + 48, Endian.little);
  }
  final entries = <String, ReadZipEntry>{};
  var p = cdOffset;
  for (var i = 0; i < count; i++) {
    expectSig(data, p, 0x02014b50);
    final method = data.getUint16(p + 10, Endian.little);
    final crc = data.getUint32(p + 16, Endian.little);
    final csize = data.getUint32(p + 20, Endian.little);
    final size = data.getUint32(p + 24, Endian.little);
    final nameLen = data.getUint16(p + 28, Endian.little);
    final extraLen = data.getUint16(p + 30, Endian.little);
    final commentLen = data.getUint16(p + 32, Endian.little);
    final local = data.getUint32(p + 42, Endian.little);
    final name = utf8.decode(zip.sublist(p + 46, p + 46 + nameLen));
    expectSig(data, local, 0x04034b50);
    final lName = data.getUint16(local + 26, Endian.little);
    final lExtra = data.getUint16(local + 28, Endian.little);
    final start = local + 30 + lName + lExtra;
    entries[name] = ReadZipEntry(
      name,
      method,
      crc,
      Uint8List.sublistView(zip, start, start + csize),
      size,
    );
    p += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

/// Throws unless [data] holds [signature] at [offset].
void expectSig(ByteData data, int offset, int signature) {
  if (data.getUint32(offset, Endian.little) != signature) {
    throw FormatException('Bad zip signature at $offset');
  }
}

/// Extensions of audio files that must never appear in a backup.
const audioExtensions = {
  '.aac',
  '.flac',
  '.m4a',
  '.m4b',
  '.mp3',
  '.ogg',
  '.opus',
  '.wav',
};

/// The fixed library used by the golden fixture and several tests.
({
  FakeLibrary library,
  FakeProgress progress,
  FakeSettings settings,
  MemoryImportFileSystem source,
})
fixedLibrary() {
  final added = DateTime.utc(2026, 1, 2, 3, 4, 5);
  const folderId = '11111111-0000-4000-8000-000000000001';
  const emptyFolderId = '11111111-0000-4000-8000-000000000002';
  const book1 = '22222222-0000-4000-8000-000000000001';
  const book2 = '22222222-0000-4000-8000-000000000002';
  final b1 = LibraryBook(
    id: book1,
    parentId: folderId,
    sortOrder: 0,
    title: 'Книга One',
    addedAt: added,
    author: 'A. Writer',
    coverPath: 'Covers/$book1.jpg',
    sourceId: 'import',
    contentHash: 'abc123',
  );
  final b2 = LibraryBook(
    id: book2,
    parentId: null,
    sortOrder: 1,
    title: 'Loose Book',
    addedAt: added,
    sourceUrl: 'https://example.invalid/b2',
  );
  final library = FakeLibrary(
    {
      null: [
        LibraryFolder(
          id: folderId,
          parentId: null,
          sortOrder: 0,
          title: 'Series',
          addedAt: added,
        ),
        b2,
        LibraryFolder(
          id: emptyFolderId,
          parentId: null,
          sortOrder: 2,
          title: 'Empty',
          addedAt: added,
        ),
      ],
      folderId: [b1],
    },
    {
      book1: BookDetails(
        book: b1,
        files: const [
          BookFile(
            id: '33333333-0000-4000-8000-000000000001',
            index: 0,
            relativePath: 'part1.mp3',
            durationMs: 60000,
            sizeBytes: 1000,
          ),
          BookFile(
            id: '33333333-0000-4000-8000-000000000002',
            index: 1,
            relativePath: 'sub/part2.mp3',
            durationMs: 30000,
            sizeBytes: 2000,
          ),
        ],
        chapters: const [
          BookChapter(
            id: '44444444-0000-4000-8000-000000000001',
            index: 0,
            title: 'One',
            startMs: 0,
            endMs: 60000,
          ),
        ],
      ),
    },
  );
  final progress = FakeProgress({
    book1: BookProgress(
      bookId: book1,
      positionMs: 4200,
      lastPlayedAt: DateTime.utc(2026, 2, 3, 4, 5, 6),
      speed: 1.5,
    ),
    book2: const BookProgress(bookId: book2, finished: true, positionMs: 99),
  });
  final settings = FakeSettings({
    'library.sort': 'title',
    'theme.mode': 'dark',
    'zz.future_key': 'kept',
    'plugin.apiToken': 'must-not-leave',
    'watch.folder': '$fixedRoot/Inbox',
  });
  final source = MemoryImportFileSystem()
    ..addFile('$fixedRoot/Covers/$book1.jpg', [0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9])
    ..addGeneratedFile('$fixedRoot/Books/$book1/part1.mp3', 80 * 1024 * 1024);
  return (
    library: library,
    progress: progress,
    settings: settings,
    source: source,
  );
}

/// The storage root of [fixedLibrary].
const fixedRoot = '/data/golpo-root';

/// The fixed clock of the golden fixture.
final fixedNow = DateTime.utc(2026, 12, 9, 12, 30, 45);
