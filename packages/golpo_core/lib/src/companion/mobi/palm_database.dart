/// The PalmDB layer of a MOBI file (add-companion-texts task 2.7): the
/// 78-byte database header, the record table and bounded random-access
/// reads of single records. Shared with the DRM check (task 1.6), which
/// reads only the header and the PalmDOC header of record 0 through
/// [probeMobiHeader].
library;

import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import 'mobi_result.dart';

/// Size of the PalmDB header.
const palmDbHeaderBytes = 78;

/// Size of one record-table entry.
const palmDbRecordEntryBytes = 8;

/// Size of the PalmDOC header at the start of record 0.
const palmDocHeaderBytes = 16;

/// Bounded random-access reads of one file.
abstract interface class MobiByteSource {
  /// Size of the file in bytes.
  int get length;

  /// Exactly [count] bytes at [offset]. Throws [MobiError] when the range is
  /// not inside the file or the file cannot be read.
  Future<Uint8List> read(int offset, int count);

  /// Releases the file.
  Future<void> close();
}

/// A [MobiByteSource] over bytes already in memory (tests, fuzzing).
final class MobiMemorySource implements MobiByteSource {
  MobiMemorySource(this._bytes);

  final Uint8List _bytes;

  @override
  int get length => _bytes.length;

  @override
  Future<Uint8List> read(int offset, int count) async {
    _checkRange(offset, count, length);
    return Uint8List.sublistView(_bytes, offset, offset + count);
  }

  @override
  Future<void> close() async {}
}

/// A [MobiByteSource] over a [ChunkReader]. Reads are serialised, so calls
/// from several futures at once do not interleave seeks.
final class MobiFileSource implements MobiByteSource {
  MobiFileSource(this._reader, this.length);

  final ChunkReader _reader;

  @override
  final int length;

  Future<void> _last = Future.value();
  bool _closed = false;

  @override
  Future<Uint8List> read(int offset, int count) {
    _checkRange(offset, count, length);
    final done = _last.then((_) => _readNow(offset, count));
    _last = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  Future<Uint8List> _readNow(int offset, int count) async {
    if (_closed) {
      throw const MobiError(MobiProblem.unreadable, 'file closed');
    }
    try {
      await _reader.setPosition(offset);
      final out = Uint8List(count);
      var filled = 0;
      while (filled < count) {
        final chunk = Uint8List(count - filled);
        final n = await _reader.readInto(chunk, chunk.length);
        if (n <= 0) {
          throw MobiError(
            MobiProblem.truncated,
            'file ended at ${offset + filled}',
          );
        }
        out.setRange(filled, filled + n, chunk);
        filled += n;
      }
      return out;
    } on MobiError {
      rethrow;
    } on ImportIoException catch (e) {
      throw MobiError(MobiProblem.unreadable, e.message);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _last;
      await _reader.close();
    } on Object {
      // Closing is best effort.
    }
  }
}

void _checkRange(int offset, int count, int length) {
  if (offset < 0 || count < 0 || offset > length || count > length - offset) {
    throw MobiError(
      MobiProblem.truncated,
      '$count bytes at $offset outside a file of $length bytes',
    );
  }
}

/// The PalmDB header and the validated record table.
final class PalmDatabase {
  const PalmDatabase({
    required this.name,
    required this.type,
    required this.creator,
    required this.recordOffsets,
    required this.fileLength,
  });

  /// The database name (up to 31 Latin-1 characters before the first NUL).
  final String name;

  /// The four-character type (`BOOK` or `TEXt`).
  final String type;

  /// The four-character creator (`MOBI` or `REAd`).
  final String creator;

  /// Start offset of each record; ascending, inside the file.
  final List<int> recordOffsets;

  final int fileLength;

  int get recordCount => recordOffsets.length;

  /// `type` plus `creator`: `BOOKMOBI` or `TEXtREAd`.
  String get identifier => '$type$creator';

  /// Start of record [index].
  int start(int index) => recordOffsets[index];

  /// End (exclusive) of record [index]: the next record's start, or the end
  /// of the file for the last record.
  int end(int index) =>
      index + 1 < recordOffsets.length ? recordOffsets[index + 1] : fileLength;

  /// Length of record [index].
  int recordLength(int index) => end(index) - start(index);

  /// Reads the PalmDB header and record table of [source]. Throws
  /// [MobiError] unless the header is complete, the type is `BOOKMOBI` or
  /// `TEXtREAd`, there is at least one record and every record starts after
  /// the table, inside the file, at or after the previous one.
  static Future<PalmDatabase> read(MobiByteSource source) async {
    final size = source.length;
    mobiCheck(
      size >= palmDbHeaderBytes,
      MobiProblem.truncated,
      'only $size bytes',
    );
    final head = await source.read(0, palmDbHeaderBytes);
    final type = String.fromCharCodes(head, 60, 64);
    final creator = String.fromCharCodes(head, 64, 68);
    final id = '$type$creator';
    mobiCheck(
      id == 'BOOKMOBI' || id == 'TEXtREAd',
      MobiProblem.notMobi,
      'PalmDB type is not BOOKMOBI or TEXtREAd',
    );
    final count = ByteData.sublistView(head).getUint16(76);
    mobiCheck(count >= 1, MobiProblem.truncated, 'no records');
    final tableEnd = palmDbHeaderBytes + palmDbRecordEntryBytes * count;
    mobiCheck(
      tableEnd <= size,
      MobiProblem.truncated,
      'record table of $count entries cut off',
    );
    final table = ByteData.sublistView(
      await source.read(palmDbHeaderBytes, tableEnd - palmDbHeaderBytes),
    );
    final offsets = List<int>.filled(count, 0);
    var previous = tableEnd;
    for (var i = 0; i < count; i++) {
      final offset = table.getUint32(i * palmDbRecordEntryBytes);
      if (offset < previous || offset > size) {
        throw MobiError(
          MobiProblem.truncated,
          'record $i at $offset (previous end $previous, file $size)',
        );
      }
      offsets[i] = offset;
      previous = offset;
    }
    var nameEnd = 0;
    while (nameEnd < 32 && head[nameEnd] != 0) {
      nameEnd++;
    }
    return PalmDatabase(
      name: String.fromCharCodes(head, 0, nameEnd),
      type: type,
      creator: creator,
      recordOffsets: List.unmodifiable(offsets),
      fileLength: size,
    );
  }
}

/// The fields of the PalmDOC header (and, when present, the start of the
/// MOBI header) that decide whether a file can be read at all.
final class MobiHeaderProbe {
  const MobiHeaderProbe({
    required this.compression,
    required this.encryption,
    this.textEncoding,
  });

  /// PalmDOC header byte 0: 1 none, 2 PalmDOC, 17480 HUFF/CDIC.
  final int compression;

  /// PalmDOC header byte 12: 0 for none; anything else is DRM.
  final int encryption;

  /// MOBI header text encoding (record 0 byte 28), or null when record 0
  /// holds no MOBI header.
  final int? textEncoding;
}

/// Reads only the PalmDB header, the first record-table entry and the first
/// 32 bytes of record 0 (when the file has them), checking every offset
/// against the file size. Throws [MobiError] ([MobiProblem.truncated]) when
/// the PalmDOC header is not in the file.
///
/// The record table beyond its first entry is not examined: the container
/// reader ([PalmDatabase.read]) validates it when the book is converted.
Future<MobiHeaderProbe> probeMobiHeader(MobiByteSource source) async {
  final size = source.length;
  const minimum = palmDbHeaderBytes + palmDbRecordEntryBytes;
  mobiCheck(size >= minimum, MobiProblem.truncated, 'only $size bytes');
  final head = ByteData.sublistView(await source.read(0, minimum));
  final records = head.getUint16(76);
  mobiCheck(records >= 1, MobiProblem.truncated, 'no records');
  final record0 = head.getUint32(78);
  if (record0 < palmDbHeaderBytes + palmDbRecordEntryBytes * records ||
      record0 + palmDocHeaderBytes > size) {
    throw MobiError(
      MobiProblem.truncated,
      'record 0 at $record0 of $size bytes',
    );
  }
  final available = size - record0 < 32 ? palmDocHeaderBytes : 32;
  final r0 = await source.read(record0, available);
  final d = ByteData.sublistView(r0);
  int? encoding;
  if (available >= 32 && String.fromCharCodes(r0, 16, 20) == 'MOBI') {
    encoding = d.getUint32(28);
  }
  return MobiHeaderProbe(
    compression: d.getUint16(0),
    encryption: d.getUint16(12),
    textEncoding: encoding,
  );
}
