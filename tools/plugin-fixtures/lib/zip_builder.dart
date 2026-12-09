/// A zip writer for tests that emits well-formed archives and, on request,
/// deliberately malformed ones (every header field can be overridden), so
/// hostile cases never depend on a library refusing to create them.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

/// CRC-32 (ISO-HDLC) of [bytes]. Deliberately independent of the host's own
/// implementation, so the writer under test never shares code with the
/// reader that checks it.
int zipCrc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (var i = 0; i < bytes.length; i++) {
    c = _crcTable[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Unix regular file, mode 0644, in the upper half of the external
/// attributes.
const unixRegularFile = 0x81A4 << 16;

/// Unix symbolic link, mode 0777.
const unixSymlink = 0xA1FF << 16;

/// Unix directory, mode 0755.
const unixDirectory = 0x41ED << 16;

/// Unix FIFO.
const unixFifo = 0x11A4 << 16;

/// One entry to write. Central directory values come first; the `local*`
/// fields override the local header copy only.
class ZipEntry {
  ZipEntry(
    this.name,
    List<int> data, {
    this.method = 8,
    this.flags = 0,
    this.versionNeeded = 20,
    this.versionMadeBy = 0x0314, // Unix, spec 2.0
    this.externalAttributes = unixRegularFile,
    this.nameBytes,
    this.localNameBytes,
    this.crc,
    this.compressedSize,
    this.uncompressedSize,
    this.localCrc,
    this.localCompressedSize,
    this.localUncompressedSize,
    this.localMethod,
    this.localFlags,
    this.localVersionNeeded,
    this.extra = const [],
    this.localExtra = const [],
    this.compressedData,
    this.comment = const [],
    this.localOffset,
    this.diskStart = 0,
  }) : data = Uint8List.fromList(data);

  final String name;
  final Uint8List data;
  final int method;
  final int flags;
  final int versionNeeded;
  final int versionMadeBy;
  final int externalAttributes;
  final List<int>? nameBytes;
  final List<int>? localNameBytes;
  final int? crc;
  final int? compressedSize;
  final int? uncompressedSize;
  final int? localCrc;
  final int? localCompressedSize;
  final int? localUncompressedSize;
  final int? localMethod;
  final int? localFlags;
  final int? localVersionNeeded;
  final List<int> extra;
  final List<int> localExtra;

  /// Raw bytes stored as the entry's data, replacing the compressed [data].
  final List<int>? compressedData;
  final List<int> comment;

  /// Central directory offset override (for overlap tests).
  final int? localOffset;
  final int diskStart;
}

/// Raw deflate of [data].
Uint8List deflateRaw(List<int> data) =>
    Uint8List.fromList(ZLibEncoder(raw: true, level: 9).convert(data));

/// Builds an archive from [entries].
///
/// Archive-level corruption: [prefix] and [suffix] bytes, an archive
/// [comment], [entryCount], [centralSize] and [centralOffset] overrides,
/// [dropFromCentral] (indexes written locally but not listed), and
/// [disk] numbers.
Uint8List buildZip(
  List<ZipEntry> entries, {
  List<int> prefix = const [],
  List<int> suffix = const [],
  List<int> comment = const [],
  int? entryCount,
  int? centralSize,
  int? centralOffset,
  Set<int> dropFromCentral = const {},
  int disk = 0,
  List<int> beforeEnd = const [],
}) {
  final out = BytesBuilder()..add(prefix);
  final offsets = <int>[];
  final payloads = <Uint8List>[];
  for (final e in entries) {
    final payload = e.compressedData != null
        ? Uint8List.fromList(e.compressedData!)
        : (e.method == 8 ? deflateRaw(e.data) : e.data);
    payloads.add(payload);
    offsets.add(out.length);
    final name = e.localNameBytes ?? e.nameBytes ?? utf8.encode(e.name);
    final h = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, e.localVersionNeeded ?? e.versionNeeded, Endian.little)
      ..setUint16(6, e.localFlags ?? e.flags, Endian.little)
      ..setUint16(8, e.localMethod ?? e.method, Endian.little)
      ..setUint16(10, 0, Endian.little)
      ..setUint16(12, 0x5A21, Endian.little)
      ..setUint32(14, e.localCrc ?? e.crc ?? zipCrc32(e.data), Endian.little)
      ..setUint32(
        18,
        e.localCompressedSize ?? e.compressedSize ?? payload.length,
        Endian.little,
      )
      ..setUint32(
        22,
        e.localUncompressedSize ?? e.uncompressedSize ?? e.data.length,
        Endian.little,
      )
      ..setUint16(26, name.length, Endian.little)
      ..setUint16(28, e.localExtra.length, Endian.little);
    out
      ..add(h.buffer.asUint8List())
      ..add(name)
      ..add(e.localExtra)
      ..add(payload);
  }
  final cdStart = out.length;
  var listed = 0;
  for (var i = 0; i < entries.length; i++) {
    if (dropFromCentral.contains(i)) continue;
    listed++;
    final e = entries[i];
    final name = e.nameBytes ?? utf8.encode(e.name);
    final h = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, e.versionMadeBy, Endian.little)
      ..setUint16(6, e.versionNeeded, Endian.little)
      ..setUint16(8, e.flags, Endian.little)
      ..setUint16(10, e.method, Endian.little)
      ..setUint16(12, 0, Endian.little)
      ..setUint16(14, 0x5A21, Endian.little)
      ..setUint32(16, e.crc ?? zipCrc32(e.data), Endian.little)
      ..setUint32(20, e.compressedSize ?? payloads[i].length, Endian.little)
      ..setUint32(24, e.uncompressedSize ?? e.data.length, Endian.little)
      ..setUint16(28, name.length, Endian.little)
      ..setUint16(30, e.extra.length, Endian.little)
      ..setUint16(32, e.comment.length, Endian.little)
      ..setUint16(34, e.diskStart, Endian.little)
      ..setUint16(36, 0, Endian.little)
      ..setUint32(38, e.externalAttributes, Endian.little)
      ..setUint32(
        42,
        e.localOffset ?? offsets[i] - prefix.length,
        Endian.little,
      );
    out
      ..add(h.buffer.asUint8List())
      ..add(name)
      ..add(e.extra)
      ..add(e.comment);
  }
  final cdEnd = out.length;
  out.add(beforeEnd);
  final count = entryCount ?? listed;
  final end = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(4, disk, Endian.little)
    ..setUint16(6, disk, Endian.little)
    ..setUint16(8, count, Endian.little)
    ..setUint16(10, count, Endian.little)
    ..setUint32(12, centralSize ?? cdEnd - cdStart, Endian.little)
    ..setUint32(16, centralOffset ?? cdStart - prefix.length, Endian.little)
    ..setUint16(20, comment.length, Endian.little);
  out
    ..add(end.buffer.asUint8List())
    ..add(comment)
    ..add(suffix);
  return out.takeBytes();
}

/// One extra-field record.
List<int> extraField(int id, List<int> data) {
  final h = ByteData(4)
    ..setUint16(0, id, Endian.little)
    ..setUint16(2, data.length, Endian.little);
  return [...h.buffer.asUint8List(), ...data];
}
