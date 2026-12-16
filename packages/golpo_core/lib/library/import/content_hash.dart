/// Content hashes for duplicate detection.
///
/// The design asks for "size plus partial hash, full hash on collision". The
/// partial hash is computed here; the full hash on collision belongs to the
/// duplicate handling (task 2.6) and can use [fullContentHash].
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'import_file_system.dart';

/// Bytes hashed from the start and from the end of a file: 64 KiB each.
///
/// The design leaves the window open ("can be tuned"). Two 64 KiB windows
/// cover container headers and trailers (ID3, moov atoms, FLAC metadata) and
/// cost two small reads per file whatever its size.
const int contentHashWindow = 64 * 1024;

/// Version prefix of every hash string, so the scheme can change later.
const String contentHashVersion = 'v1';

/// The partial content hash of the file at [path] whose size is [sizeBytes].
///
/// SHA-256 over a domain label, the size as 8 big-endian bytes, the first
/// [contentHashWindow] bytes and the last [contentHashWindow] bytes (the two
/// windows never overlap; a file of up to two windows is hashed whole).
/// Result: `v1:<size>:<64 hex digits>`. Reads at most two windows through one
/// buffer, so memory does not depend on the file size.
Future<String> partialContentHash(
  ImportFileSystem fs,
  String path,
  int sizeBytes, {
  int window = contentHashWindow,
}) async {
  final reader = await fs.openRead(path);
  try {
    return await partialContentHashOf(reader, sizeBytes, window: window);
  } finally {
    await reader.close();
  }
}

/// [partialContentHash] read through an open [reader] (for example a linked
/// document's descriptor) of a file of [sizeBytes]. Moves the reader's
/// position and does not close it.
Future<String> partialContentHashOf(
  ChunkReader reader,
  int sizeBytes, {
  int window = contentHashWindow,
}) async {
  final out = _DigestSink();
  final input = sha256.startChunkedConversion(out)
    ..add(utf8.encode('golpo-content-$contentHashVersion\n'))
    ..add(_bigEndian64(sizeBytes));
  final buffer = Uint8List(window);
  await reader.setPosition(0);
  final head = min(sizeBytes, window);
  await _readExactly(reader, buffer, head, input);
  final tail = min(sizeBytes - head, window);
  if (tail > 0) {
    await reader.setPosition(sizeBytes - tail);
    await _readExactly(reader, buffer, tail, input);
  }
  input.close();
  return '$contentHashVersion:$sizeBytes:${out.value}';
}

/// SHA-256 of the whole file at [path], read in [chunkSize] chunks through
/// one buffer. Result: `v1full:<size>:<64 hex digits>`.
Future<String> fullContentHash(
  ImportFileSystem fs,
  String path,
  int sizeBytes, {
  int chunkSize = 1024 * 1024,
}) async {
  final reader = await fs.openRead(path);
  try {
    return await fullContentHashOf(reader, sizeBytes, chunkSize: chunkSize);
  } finally {
    await reader.close();
  }
}

/// [fullContentHash] read through an open [reader] of a file of
/// [sizeBytes]. Moves the reader's position and does not close it.
Future<String> fullContentHashOf(
  ChunkReader reader,
  int sizeBytes, {
  int chunkSize = 1024 * 1024,
}) async {
  final out = _DigestSink();
  final input = sha256.startChunkedConversion(out);
  final buffer = Uint8List(chunkSize);
  await reader.setPosition(0);
  var left = sizeBytes;
  while (left > 0) {
    final n = min(left, chunkSize);
    await _readExactly(reader, buffer, n, input);
    left -= n;
  }
  input.close();
  return '${contentHashVersion}full:$sizeBytes:${out.value}';
}

/// The hash of a book made of files with [fileHashes] in play order.
///
/// A one-file book has the hash of its file. Several files give
/// `v1m:<total size>:<SHA-256 of the file hashes joined by newlines>`.
String bookContentHash(List<String> fileHashes) {
  if (fileHashes.length == 1) return fileHashes.single;
  var total = 0;
  for (final h in fileHashes) {
    total += int.tryParse(h.split(':').elementAtOrNull(1) ?? '') ?? 0;
  }
  final digest = sha256.convert(utf8.encode(fileHashes.join('\n')));
  return '${contentHashVersion}m:$total:$digest';
}

/// Feeds exactly [length] bytes from [reader] to [into], always reading into
/// the start of the same [buffer] (the hash sink copies what it keeps).
Future<void> _readExactly(
  ChunkReader reader,
  Uint8List buffer,
  int length,
  Sink<List<int>> into,
) async {
  var done = 0;
  while (done < length) {
    final got = await reader.readInto(
      buffer,
      min(buffer.length, length - done),
    );
    if (got <= 0) {
      throw const ImportIoException(
        ImportIoErrorKind.other,
        'The file ended before its recorded size.',
      );
    }
    into.add(Uint8List.sublistView(buffer, 0, got));
    done += got;
  }
}

Uint8List _bigEndian64(int value) {
  final bytes = ByteData(8)
    ..setUint32(0, value ~/ 0x100000000)
    ..setUint32(4, value % 0x100000000);
  return bytes.buffer.asUint8List();
}

final class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
