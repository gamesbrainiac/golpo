/// Builds zip archives byte by byte for the zip import tests, including the
/// malformed ones no archiver would write.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

/// One entry of a test archive.
final class ZipFixtureEntry {
  ZipFixtureEntry(
    Object name,
    List<int> data, {
    this.method = 8,
    this.flags = 0,
    this.versionMadeBy = 20,
    this.externalAttributes = 0,
    this.declaredSize,
    this.declaredCompressedSize,
    this.corruptData = false,
    this.localName,
  }) : nameBytes = name is String
           ? Uint8List.fromList(utf8.encode(name))
           : Uint8List.fromList(name as List<int>),
       data = Uint8List.fromList(data);

  /// A Unix symbolic link pointing at [target].
  factory ZipFixtureEntry.symlink(String name, String target) =>
      ZipFixtureEntry(
        name,
        utf8.encode(target),
        method: 0,
        versionMadeBy: 0x031E,
        externalAttributes: 0xA1FF << 16,
      );

  /// A folder entry.
  factory ZipFixtureEntry.folder(String name) =>
      ZipFixtureEntry(name, const [], method: 0, externalAttributes: 0x10);

  final Uint8List nameBytes;
  final Uint8List data;
  final int method;
  final int flags;
  final int versionMadeBy;
  final int externalAttributes;

  /// Uncompressed size written in the headers instead of the real one.
  final int? declaredSize;

  /// Compressed size written in the central directory instead of the real
  /// one.
  final int? declaredCompressedSize;

  /// Flips bytes in the middle of the stored data after compressing.
  final bool corruptData;

  /// A different name for the local header only.
  final String? localName;
}

/// The bytes of a zip archive holding [entries].
Uint8List buildZip(List<ZipFixtureEntry> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  for (final e in entries) {
    final offset = out.length;
    var payload = e.method == 8
        ? Uint8List.fromList(ZLibEncoder(raw: true).convert(e.data))
        : e.data;
    if (e.corruptData && payload.isNotEmpty) {
      payload = Uint8List.fromList(payload);
      final mid = payload.length ~/ 2;
      for (var i = mid; i < math.min(payload.length, mid + 16); i++) {
        payload[i] ^= 0x5A;
      }
    }
    final crc = zipCrc32Update(0, e.data);
    final size = e.declaredSize ?? e.data.length;
    final compressed = e.declaredCompressedSize ?? payload.length;
    final localName = e.localName == null
        ? e.nameBytes
        : Uint8List.fromList(utf8.encode(e.localName!));
    out
      ..add(_u32(0x04034b50))
      ..add(_u16(20))
      ..add(_u16(e.flags))
      ..add(_u16(e.method))
      ..add(_u16(0))
      ..add(_u16(0x21))
      ..add(_u32(crc))
      ..add(_u32(payload.length))
      ..add(_u32(size))
      ..add(_u16(localName.length))
      ..add(_u16(0))
      ..add(localName)
      ..add(payload);
    central
      ..add(_u32(0x02014b50))
      ..add(_u16(e.versionMadeBy))
      ..add(_u16(20))
      ..add(_u16(e.flags))
      ..add(_u16(e.method))
      ..add(_u16(0))
      ..add(_u16(0x21))
      ..add(_u32(crc))
      ..add(_u32(compressed))
      ..add(_u32(size))
      ..add(_u16(e.nameBytes.length))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(e.externalAttributes))
      ..add(_u32(offset))
      ..add(e.nameBytes);
  }
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out
    ..add(cd)
    ..add(_eocd(entries.length, cd.length, cdOffset));
  return out.takeBytes();
}

/// A stored archive whose first entry's data holds the second entry's
/// local header and data: two entries sharing bytes, the overlap some zip
/// bombs are built from.
Uint8List buildOverlappingZip(Uint8List data) {
  final crc = zipCrc32Update(0, data);
  final inner = Uint8List.fromList([
    ..._local('02.mp3', crc, data.length),
    ...data,
  ]);
  final outerCrc = zipCrc32Update(0, inner);
  final body = [..._local('01.mp3', outerCrc, inner.length), ...inner];
  final cd = [
    ..._central('01.mp3', outerCrc, inner.length, 0),
    ..._central('02.mp3', crc, data.length, 36),
  ];
  return Uint8List.fromList([
    ...body,
    ...cd,
    ..._eocd(2, cd.length, body.length),
  ]);
}

List<int> _local(String name, int crc, int size) => [
  ..._u32(0x04034b50),
  ..._u16(20),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0x21),
  ..._u32(crc),
  ..._u32(size),
  ..._u32(size),
  ..._u16(name.length),
  ..._u16(0),
  ...name.codeUnits,
];

List<int> _central(String name, int crc, int size, int offset) => [
  ..._u32(0x02014b50),
  ..._u16(20),
  ..._u16(20),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0x21),
  ..._u32(crc),
  ..._u32(size),
  ..._u32(size),
  ..._u16(name.length),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u32(0),
  ..._u32(offset),
  ...name.codeUnits,
];

Uint8List _eocd(int count, int cdSize, int cdOffset) => Uint8List.fromList([
  ..._u32(0x06054b50),
  ..._u16(0),
  ..._u16(0),
  ..._u16(count),
  ..._u16(count),
  ..._u32(cdSize),
  ..._u32(cdOffset),
  ..._u16(0),
]);

/// A stored archive whose entries declare [sizes] bytes of zeros without
/// holding them: a [ZipSource] reading a sparse layout, for size and space
/// checks that must stop before any byte is extracted. Counts the bytes
/// read in [bytesRead].
final class SparseZip {
  SparseZip(Map<String, int> sizes, {this.displayName = 'big.zip'}) {
    final central = BytesBuilder();
    var offset = 0;
    for (final MapEntry(key: name, value: size) in sizes.entries) {
      final n = utf8.encode(name);
      final header = BytesBuilder()
        ..add(_u32(0x04034b50))
        ..add(_u16(20))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0x21))
        ..add(_u32(0))
        ..add(_u32(size))
        ..add(_u32(size))
        ..add(_u16(n.length))
        ..add(_u16(0))
        ..add(n);
      _segments[offset] = header.takeBytes();
      central
        ..add(_u32(0x02014b50))
        ..add(_u16(20))
        ..add(_u16(20))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0x21))
        ..add(_u32(0))
        ..add(_u32(size))
        ..add(_u32(size))
        ..add(_u16(n.length))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u32(0))
        ..add(_u32(offset))
        ..add(n);
      offset += 30 + n.length + size;
    }
    final cd = central.takeBytes();
    _segments[offset] = Uint8List.fromList([
      ...cd,
      ..._eocd(sizes.length, cd.length, offset),
    ]);
    length = offset + _segments[offset]!.length;
  }

  final String displayName;
  final Map<int, Uint8List> _segments = {};
  late final int length;

  /// Bytes handed out by readers of this archive.
  int bytesRead = 0;

  ZipSource get source => ZipSource(
    displayName: displayName,
    sizeBytes: length,
    open: () async => _SparseReader(this),
  );

  int _byteAt(int position) {
    for (final MapEntry(key: start, value: bytes) in _segments.entries) {
      if (position >= start && position < start + bytes.length) {
        return bytes[position - start];
      }
    }
    return 0;
  }
}

final class _SparseReader implements ChunkReader {
  _SparseReader(this._zip);
  final SparseZip _zip;
  int _position = 0;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    final n = math.min(length, _zip.length - _position);
    if (n <= 0) return 0;
    for (var i = 0; i < n; i++) {
      buffer[i] = _zip._byteAt(_position + i);
    }
    _position += n;
    _zip.bytesRead += n;
    return n;
  }

  @override
  Future<void> setPosition(int position) async => _position = position;

  @override
  Future<void> close() async {}
}

List<int> _u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
List<int> _u32(int v) => [
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];
