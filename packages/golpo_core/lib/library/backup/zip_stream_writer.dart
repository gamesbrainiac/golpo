/// A small streaming zip writer in pure Dart.
///
/// Entries are written one after the other with a data descriptor (their size
/// and CRC are not known up front), so an entry can be fed from a stream and
/// memory stays bounded by [ZipStreamWriter.bufferSize]. The central
/// directory at the end is what readers use, so standard tools open it.
/// Compression is optional: pass a [ZipDeflaterFactory] (the `dart:io` one is
/// in `package:golpo_core/library_backup_io.dart`) or leave entries stored.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../import/import_file_system.dart';

/// Raw (headerless) deflate of one entry, fed in chunks.
abstract interface class ZipDeflater {
  /// Compresses [chunk] and returns the output produced so far (maybe empty).
  Uint8List add(List<int> chunk);

  /// Ends the stream and returns the remaining output.
  Uint8List finish();
}

/// Creates a fresh [ZipDeflater] per entry.
typedef ZipDeflaterFactory = ZipDeflater Function();

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c;
  }
  return table;
}();

/// CRC-32 (ISO-HDLC) of [bytes] continuing from [crc] (0 to start).
int zipCrc32Update(int crc, List<int> bytes) {
  var c = crc ^ 0xFFFFFFFF;
  for (var i = 0; i < bytes.length; i++) {
    c = _crcTable[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// What was written for one entry.
final class ZipEntryRecord {
  const ZipEntryRecord({
    required this.name,
    required this.method,
    required this.crc32,
    required this.compressedSize,
    required this.size,
    required this.offset,
    required this.sha256,
  });

  /// Entry name (forward slashes).
  final String name;

  /// 0 stored, 8 deflate.
  final int method;

  /// CRC-32 of the uncompressed bytes.
  final int crc32;

  /// Bytes stored in the archive.
  final int compressedSize;

  /// Uncompressed size.
  final int size;

  /// Offset of the local header.
  final int offset;

  /// Lower-case hex SHA-256 of the uncompressed bytes.
  final String sha256;
}

/// Writes a zip archive to a [ChunkWriter].
final class ZipStreamWriter {
  ZipStreamWriter(
    this._out, {
    required DateTime modified,
    this._deflater,
    this.bufferSize = 64 * 1024,
  }) : _buffer = Uint8List(bufferSize),
       _dosTime = _dosTimeOf(modified.toUtc());

  final ChunkWriter _out;
  final ZipDeflaterFactory? _deflater;
  final Uint8List _buffer;
  final (int, int) _dosTime;

  /// The largest single write handed to the destination.
  final int bufferSize;

  int _fill = 0;
  int _offset = 0;
  final List<ZipEntryRecord> _entries = [];

  /// Entries written so far.
  List<ZipEntryRecord> get entries => List.unmodifiable(_entries);

  /// Bytes accepted so far (including those still buffered).
  int get bytesWritten => _offset;

  static (int, int) _dosTimeOf(DateTime t) {
    if (t.year < 1980) return (0x21, 0); // 1980-01-01 00:00
    final time = (t.hour << 11) | (t.minute << 5) | (t.second ~/ 2);
    final date = ((t.year - 1980) << 9) | (t.month << 5) | t.day;
    return (date, time);
  }

  Future<void> _put(List<int> bytes) async {
    var from = 0;
    while (from < bytes.length) {
      final n = bytes.length - from < bufferSize - _fill
          ? bytes.length - from
          : bufferSize - _fill;
      _buffer.setRange(_fill, _fill + n, bytes, from);
      _fill += n;
      from += n;
      _offset += n;
      if (_fill == bufferSize) await _drain();
    }
  }

  Future<void> _drain() async {
    if (_fill == 0) return;
    final n = _fill;
    _fill = 0;
    await _out.write(_buffer, n);
  }

  /// Adds an entry fed from [data]. Compressed when a deflater was given and
  /// [compress] is true. Throws [ArgumentError] for an unsafe [name].
  Future<ZipEntryRecord> addStream(
    String name,
    Stream<List<int>> data, {
    bool compress = true,
  }) async {
    final nameBytes = _checkName(name);
    final deflater = compress ? _deflater?.call() : null;
    final method = deflater == null ? 0 : 8;
    final offset = _offset;
    if (offset >= 0xFFFFFFFF) {
      throw StateError('The archive is too large for this writer.');
    }
    final header = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 0x0808, Endian.little) // data descriptor, UTF-8 names
      ..setUint16(8, method, Endian.little)
      ..setUint16(10, _dosTime.$2, Endian.little)
      ..setUint16(12, _dosTime.$1, Endian.little)
      ..setUint16(26, nameBytes.length, Endian.little);
    await _put(header.buffer.asUint8List());
    await _put(nameBytes);

    var crc = 0;
    var size = 0;
    var stored = 0;
    final digestSink = _DigestSink();
    final hash = sha256.startChunkedConversion(digestSink);
    await for (final chunk in data) {
      if (chunk.isEmpty) continue;
      crc = zipCrc32Update(crc, chunk);
      size += chunk.length;
      hash.add(chunk);
      if (deflater == null) {
        stored += chunk.length;
        await _put(chunk);
      } else {
        final out = deflater.add(chunk);
        stored += out.length;
        await _put(out);
      }
    }
    if (deflater != null) {
      final out = deflater.finish();
      stored += out.length;
      await _put(out);
    }
    hash.close();
    if (size >= 0xFFFFFFFF || stored >= 0xFFFFFFFF) {
      throw StateError('Entry $name is too large for this writer.');
    }
    final descriptor = ByteData(16)
      ..setUint32(0, 0x08074b50, Endian.little)
      ..setUint32(4, crc, Endian.little)
      ..setUint32(8, stored, Endian.little)
      ..setUint32(12, size, Endian.little);
    await _put(descriptor.buffer.asUint8List());
    final record = ZipEntryRecord(
      name: name,
      method: method,
      crc32: crc,
      compressedSize: stored,
      size: size,
      offset: offset,
      sha256: digestSink.digest.toString(),
    );
    _entries.add(record);
    return record;
  }

  /// Adds an entry holding [bytes].
  Future<ZipEntryRecord> addBytes(
    String name,
    List<int> bytes, {
    bool compress = true,
  }) => addStream(name, Stream.value(bytes), compress: compress);

  /// Writes the central directory and flushes everything to the destination.
  /// The writer cannot be used afterwards. Does not close the destination.
  Future<void> finish() async {
    final cdStart = _offset;
    for (final e in _entries) {
      final name = _checkName(e.name);
      final h = ByteData(46)
        ..setUint32(0, 0x02014b50, Endian.little)
        ..setUint16(4, 0x0314, Endian.little)
        ..setUint16(6, 20, Endian.little)
        ..setUint16(8, 0x0808, Endian.little)
        ..setUint16(10, e.method, Endian.little)
        ..setUint16(12, _dosTime.$2, Endian.little)
        ..setUint16(14, _dosTime.$1, Endian.little)
        ..setUint32(16, e.crc32, Endian.little)
        ..setUint32(20, e.compressedSize, Endian.little)
        ..setUint32(24, e.size, Endian.little)
        ..setUint16(28, name.length, Endian.little)
        ..setUint32(38, 0x81A4 << 16, Endian.little)
        ..setUint32(42, e.offset, Endian.little);
      await _put(h.buffer.asUint8List());
      await _put(name);
    }
    final cdSize = _offset - cdStart;
    final count = _entries.length;
    final needZip64 = count >= 0xFFFF || cdStart >= 0xFFFFFFFF;
    if (needZip64) {
      final eocd64Offset = _offset;
      final r = ByteData(56)
        ..setUint32(0, 0x06064b50, Endian.little)
        ..setUint64(4, 44, Endian.little)
        ..setUint16(12, 0x0314, Endian.little)
        ..setUint16(14, 45, Endian.little)
        ..setUint64(24, count, Endian.little)
        ..setUint64(32, count, Endian.little)
        ..setUint64(40, cdSize, Endian.little)
        ..setUint64(48, cdStart, Endian.little);
      await _put(r.buffer.asUint8List());
      final l = ByteData(20)
        ..setUint32(0, 0x07064b50, Endian.little)
        ..setUint64(8, eocd64Offset, Endian.little)
        ..setUint32(16, 1, Endian.little);
      await _put(l.buffer.asUint8List());
    }
    final end = ByteData(22)
      ..setUint32(0, 0x06054b50, Endian.little)
      ..setUint16(8, needZip64 ? 0xFFFF : count, Endian.little)
      ..setUint16(10, needZip64 ? 0xFFFF : count, Endian.little)
      ..setUint32(12, needZip64 ? 0xFFFFFFFF : cdSize, Endian.little)
      ..setUint32(16, needZip64 ? 0xFFFFFFFF : cdStart, Endian.little);
    await _put(end.buffer.asUint8List());
    await _drain();
    await _out.flush();
  }

  static Uint8List _checkName(String name) {
    final bad =
        name.isEmpty ||
        name.startsWith('/') ||
        name.contains(r'\') ||
        name.split('/').any((s) => s.isEmpty || s == '.' || s == '..') ||
        name.codeUnits.any((c) => c < 0x20 || c == 0x7F);
    if (bad) throw ArgumentError.value(name, 'name', 'Unsafe zip entry name');
    final bytes = utf8.encode(name);
    if (bytes.length > 0xFFFF) {
      throw ArgumentError.value(name, 'name', 'Entry name too long');
    }
    return Uint8List.fromList(bytes);
  }
}

final class _DigestSink implements Sink<Digest> {
  late Digest digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
