/// The MOBI container reader (add-companion-texts task 2.7, design D5): the
/// PalmDB record table, the record 0 headers of the MOBI 6 part and of the
/// KF8 part of a combined file (EXTH 121), the decompressed text records,
/// and image records by number. Converting the markup to the internal model
/// is task 2.8 (MOBI 6) and 2.24 (KF8). Text, index and FDST record numbers
/// of the KF8 part of a combined file count from its own record 0 (the
/// record after the boundary).
///
/// Safety:
/// * the file is read with random access, one bounded record at a time; it
///   is never loaded whole;
/// * every offset and record index from the file is checked against the
///   file size or record count before use; records are ascending and do not
///   overlap ([PalmDatabase.read]);
/// * decompression is bounded per record (the declared record size plus
///   [CompanionTextLimits.mobiRecordSlackBytes], never over
///   [CompanionTextLimits.maxMobiRecordSize]), per book
///   ([CompanionTextLimits.maxMobiTextBytes]) and, for HUFF/CDIC, by depth,
///   dictionary size and a code budget;
/// * an unsupported compression or encoding is refused when the container
///   is opened, which happens while a book is linked; any non-zero
///   encryption type is DRM ([MobiProblem.encrypted]);
/// * no call throws: each returns a [MobiResult].
library;

import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import '../ingest/limits.dart';
import 'mobi_decompress.dart';
import 'mobi_header.dart';
import 'mobi_result.dart';
import 'palm_database.dart';

/// The kind of an image record, from its magic number.
enum MobiImageType {
  png('image/png'),
  jpeg('image/jpeg'),
  gif('image/gif');

  const MobiImageType(this.mediaType);

  final String mediaType;

  /// The type of [bytes] by their first bytes, or null.
  static MobiImageType? sniff(Uint8List bytes) {
    bool starts(List<int> magic) {
      if (bytes.length < magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[i] != magic[i]) return false;
      }
      return true;
    }

    if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return MobiImageType.png;
    }
    if (starts(const [0xFF, 0xD8, 0xFF])) return MobiImageType.jpeg;
    if (starts('GIF87a'.codeUnits) || starts('GIF89a'.codeUnits)) {
      return MobiImageType.gif;
    }
    return null;
  }
}

/// One image record.
final class MobiImage {
  const MobiImage({
    required this.number,
    required this.recordIndex,
    required this.type,
    required this.bytes,
  });

  /// The image number: 0 for the first image record. MOBI 6 markup names
  /// images by `recindex`, which counts from 1 (`recindex="00001"` is
  /// number 0).
  final int number;

  /// The absolute record index.
  final int recordIndex;
  final MobiImageType type;

  /// The encoded image, not decoded (decoding is the image stage's).
  final Uint8List bytes;
}

/// All decompressed text of one part.
final class MobiText {
  const MobiText({
    required this.bytes,
    required this.encoding,
    required this.recordStarts,
  });

  /// The text records, decompressed and joined, trailing entries removed.
  final Uint8List bytes;
  final MobiTextEncoding encoding;

  /// Offset in [bytes] where each text record begins.
  final List<int> recordStarts;
}

/// One part of a MOBI file: the MOBI 6 book, or the KF8 book of a combined
/// file, or the only (KF8 or MOBI 6 or PalmDOC) book.
final class MobiPart {
  MobiPart._(this._container, this.header, this.recordBase, this.recordEnd);

  final MobiContainer _container;

  /// The part's record 0 headers. Record indexes in it are relative to
  /// [recordBase]; the getters below are absolute and validated.
  final MobiHeader header;

  /// Absolute index of the part's record 0.
  final int recordBase;

  /// Absolute index one past the part's last record.
  final int recordEnd;

  HuffCdicDecoder? _huff;

  bool get isKf8 => header.isKf8;
  MobiTextEncoding get encoding => header.encoding;
  MobiMetadata get metadata => header.metadata;
  int get textRecordCount => header.textRecordCount;

  /// Absolute index of a record named by the header, or null when it is
  /// absent or not inside this part.
  int? _absolute(int? relative) {
    if (relative == null) return null;
    final abs = recordBase + relative;
    return relative > 0 && abs < recordEnd ? abs : null;
  }

  int? get firstNonBookRecord => _absolute(header.firstNonBookIndex);
  int? get firstContentRecord => _absolute(header.firstContentIndex);
  int? get lastContentRecord => _absolute(header.lastContentIndex);

  /// The INDX record of the table of contents.
  int? get ncxRecord => _absolute(header.ncxIndex);
  int? get flisRecord => _absolute(header.flisIndex);
  int? get fcisRecord => _absolute(header.fcisIndex);
  int? get fdstRecord => _absolute(header.fdstIndex);
  int? get fragmentRecord => _absolute(header.fragmentIndex);
  int? get skeletonRecord => _absolute(header.skeletonIndex);
  int? get guideRecord => _absolute(header.guideIndex);

  /// The first image (resource) record, as an absolute record index. The
  /// header counts it from the part's own record 0, which for a KF8-only
  /// file or a MOBI 6 part is the start of the file. In a combined file the
  /// images are stored once, before the boundary, and are numbered from the
  /// MOBI 6 header's first image record ([MobiContainer.readImage] uses the
  /// primary part's); the KF8 header's own field is not used, as libmobi
  /// does not use it (task 2.24).
  int? get firstImageRecord {
    final v = header.firstImageIndex;
    if (v == null || v <= 0 || v >= _container.database.recordCount) {
      return null;
    }
    return v;
  }

  int get _recordCap {
    final size = header.recordSize == 0 ? 4096 : header.recordSize;
    return size + CompanionTextLimits.mobiRecordSlackBytes;
  }

  /// Text record [i] (0-based; absolute record `recordBase + 1 + i`),
  /// decompressed, trailing entries removed.
  Future<MobiResult<Uint8List>> readTextRecord(int i) =>
      _container._guard(() => _textRecord(i));

  Future<Uint8List> _textRecord(int i) async {
    mobiCheck(
      i >= 0 && i < header.textRecordCount,
      MobiProblem.truncated,
      'text record $i of ${header.textRecordCount}',
    );
    final raw = await _container._record(
      recordBase + 1 + i,
      CompanionTextLimits.maxMobiTextRecordBytes,
    );
    final length = mobiTextLength(raw, header.extraDataFlags);
    final body = Uint8List.sublistView(raw, 0, length);
    final cap = _recordCap;
    switch (header.compression!) {
      case MobiCompression.none:
        mobiCheck(
          body.length <= cap,
          MobiProblem.overLimit,
          'text record of ${body.length} bytes',
        );
        return body;
      case MobiCompression.palmDoc:
        return decompressPalmDoc(body, cap);
      case MobiCompression.huffCdic:
        return (await _decoder()).decompress(body, cap);
    }
  }

  Future<HuffCdicDecoder> _decoder() async {
    final existing = _huff;
    if (existing != null) return existing;
    final first = _absolute(header.huffRecordIndex);
    final count = header.huffRecordCount;
    mobiCheck(
      first != null && count >= 1,
      MobiProblem.truncated,
      'HUFF/CDIC compression without a HUFF record',
    );
    mobiCheck(
      count <= CompanionTextLimits.maxMobiHuffRecords,
      MobiProblem.overLimit,
      '$count HUFF/CDIC records',
    );
    mobiCheck(
      first! + count <= recordEnd,
      MobiProblem.truncated,
      'HUFF/CDIC records past the part',
    );
    final huff = await _container._record(
      first,
      CompanionTextLimits.maxMobiHuffRecordBytes,
    );
    final cdics = <Uint8List>[
      for (var k = 1; k < count; k++)
        await _container._record(
          first + k,
          CompanionTextLimits.maxMobiHuffRecordBytes,
        ),
    ];
    return _huff = HuffCdicDecoder(huff, cdics);
  }

  /// Every text record decompressed and joined, at most
  /// [CompanionTextLimits.maxMobiTextBytes].
  Future<MobiResult<MobiText>> readText() => _container._guard(() async {
    final builder = BytesBuilder(copy: false);
    final starts = <int>[];
    for (var i = 0; i < header.textRecordCount; i++) {
      final record = await _textRecord(i);
      starts.add(builder.length);
      if (builder.length + record.length >
          CompanionTextLimits.maxMobiTextBytes) {
        throw const MobiError(
          MobiProblem.overLimit,
          'text over its size limit',
        );
      }
      builder.add(Uint8List.fromList(record));
    }
    return MobiText(
      bytes: builder.takeBytes(),
      encoding: header.encoding,
      recordStarts: List.unmodifiable(starts),
    );
  });
}

/// An open MOBI (or PalmDOC) file.
final class MobiContainer {
  MobiContainer._(this._source, this.database);

  final MobiByteSource _source;

  /// The PalmDB header and record table.
  final PalmDatabase database;

  /// The MOBI 6 (or bare PalmDOC) part; null for a KF8-only file.
  MobiPart? get mobi6 => _mobi6;
  MobiPart? _mobi6;

  /// The KF8 part: the whole book of a KF8-only file, or the part after the
  /// boundary of a combined file. Null when there is none, or when the KF8
  /// part of a combined file could not be read (see [warnings]); the MOBI 6
  /// part is then used alone.
  MobiPart? get kf8 => _kf8;
  MobiPart? _kf8;

  /// The part a converter reads by default: MOBI 6 when present.
  MobiPart get primary => (_mobi6 ?? _kf8)!;

  /// Metadata of the primary part.
  MobiMetadata get metadata => primary.metadata;

  /// Things the reader tolerated (a KF8 part it could not read, an index
  /// pointing outside the file), at most
  /// [CompanionTextLimits.maxMobiWarnings].
  List<String> get warnings => List.unmodifiable(_warnings);
  final List<String> _warnings = [];

  /// The end-of-file marker record (`E9 8E 0D 0A`), when the last record is
  /// one.
  int? get eofRecord => _eofRecord;
  int? _eofRecord;

  void _warn(String message) {
    if (_warnings.length < CompanionTextLimits.maxMobiWarnings) {
      _warnings.add(message);
    }
  }

  /// Opens the file at [path]. Never throws; the container must be
  /// [close]d when it is [MobiOk].
  static Future<MobiResult<MobiContainer>> open(
    ImportFileSystem fileSystem,
    String path,
  ) async {
    ChunkReader? reader;
    try {
      final info = await fileSystem.stat(path);
      if (info == null || !info.isFile) {
        return const MobiFailure(MobiProblem.unreadable, 'file missing');
      }
      if (info.sizeBytes > CompanionTextLimits.maxFileBytes) {
        return MobiFailure(
          MobiProblem.overLimit,
          'file of ${info.sizeBytes} bytes',
        );
      }
      reader = await fileSystem.openRead(path);
      final result = await openSource(MobiFileSource(reader, info.sizeBytes));
      reader = null; // owned by the source (closed on failure there)
      return result;
    } on ImportIoException catch (e) {
      return MobiFailure(MobiProblem.unreadable, e.message);
    } on Object catch (e) {
      return MobiFailure(MobiProblem.unreadable, '$e');
    } finally {
      if (reader != null) {
        try {
          await reader.close();
        } on Object {
          // Best effort.
        }
      }
    }
  }

  /// Opens a file already in memory (tests, fuzzing).
  static Future<MobiResult<MobiContainer>> openBytes(Uint8List bytes) =>
      openSource(MobiMemorySource(bytes));

  /// Opens [source]; closes it when the result is a failure.
  static Future<MobiResult<MobiContainer>> openSource(
    MobiByteSource source,
  ) async {
    final result = await _protect(() async {
      final db = await PalmDatabase.read(source);
      final container = MobiContainer._(source, db);
      await container._readParts();
      return container;
    });
    if (result is MobiFailure) await source.close();
    return result;
  }

  Future<void> _readParts() async {
    final db = database;
    final textBook = db.identifier == 'TEXtREAd';
    final header0 = await _header(0, requireMobiHeader: !textBook);
    _checkPart(header0, 0);
    final eof = db.recordCount - 1;
    if (eof > 0 && db.recordLength(eof) == 4) {
      final marker = await _source.read(db.start(eof), 4);
      if (marker[0] == 0xE9 &&
          marker[1] == 0x8E &&
          marker[2] == 0x0D &&
          marker[3] == 0x0A) {
        _eofRecord = eof;
      }
    }
    if (header0.isKf8) {
      final part = MobiPart._(this, header0, 0, db.recordCount);
      _kf8 = part;
      _checkIndexes(part);
      return;
    }
    final boundary = header0.metadata.kf8Boundary;
    var mobi6End = db.recordCount;
    if (boundary != null && !textBook) {
      if (boundary <= 1 + header0.textRecordCount ||
          boundary >= db.recordCount) {
        _warn('KF8 boundary $boundary outside the file; KF8 part ignored');
      } else {
        mobi6End = boundary - 1;
        await _readKf8(boundary);
      }
    }
    final part = MobiPart._(this, header0, 0, mobi6End);
    mobiCheck(
      1 + header0.textRecordCount <= mobi6End,
      MobiProblem.truncated,
      '${header0.textRecordCount} text records in $mobi6End records',
    );
    _mobi6 = part;
    _checkIndexes(part);
  }

  Future<void> _readKf8(int boundary) async {
    try {
      final h = await _header(boundary, requireMobiHeader: true);
      if (h.encryption != 0) {
        throw MobiError(
          MobiProblem.encrypted,
          'KF8 encryption type ${h.encryption}',
        );
      }
      _checkPart(h, boundary);
      if (!h.isKf8) {
        _warn('record $boundary is not a KF8 header; KF8 part ignored');
        return;
      }
      final part = MobiPart._(this, h, boundary, database.recordCount);
      _kf8 = part;
      _checkIndexes(part);
    } on MobiError catch (e) {
      if (e.problem == MobiProblem.encrypted) rethrow;
      _warn('KF8 part ignored: ${e.detail}');
    }
  }

  /// Refusals that apply to any part: DRM, compression, sizes, and text
  /// records inside the file.
  void _checkPart(MobiHeader h, int base) {
    if (h.encryption != 0) {
      throw MobiError(MobiProblem.encrypted, 'encryption type ${h.encryption}');
    }
    if (h.compression == null) {
      throw MobiError(
        MobiProblem.unsupportedCompression,
        'compression ${h.compressionCode}',
      );
    }
    mobiCheck(
      h.recordSize <= CompanionTextLimits.maxMobiRecordSize,
      MobiProblem.overLimit,
      'record size ${h.recordSize}',
    );
    mobiCheck(
      h.textLength <= CompanionTextLimits.maxMobiTextBytes,
      MobiProblem.overLimit,
      'text length ${h.textLength}',
    );
    mobiCheck(
      base + 1 + h.textRecordCount <= database.recordCount,
      MobiProblem.truncated,
      '${h.textRecordCount} text records at $base in '
      '${database.recordCount} records',
    );
  }

  void _checkIndexes(MobiPart p) {
    void check(String name, int? relative, int? absolute) {
      if (relative != null && absolute == null) {
        _warn('$name record $relative outside the part; ignored');
      }
    }

    final h = p.header;
    check('INDX', h.ncxIndex, p.ncxRecord);
    check('FLIS', h.flisIndex, p.flisRecord);
    check('FCIS', h.fcisIndex, p.fcisRecord);
    check('first image', h.firstImageIndex, p.firstImageRecord);
    check('first non-book', h.firstNonBookIndex, p.firstNonBookRecord);
    check('FDST', h.fdstIndex, p.fdstRecord);
    check('fragment', h.fragmentIndex, p.fragmentRecord);
    check('skeleton', h.skeletonIndex, p.skeletonRecord);
  }

  Future<MobiHeader> _header(
    int index, {
    required bool requireMobiHeader,
  }) async {
    final bytes = await _record(
      index,
      CompanionTextLimits.maxMobiHeaderRecordBytes,
    );
    return MobiHeader.parse(
      bytes,
      palmName: index == 0 ? database.name : '',
      requireMobiHeader: requireMobiHeader,
    );
  }

  /// The bytes of record [index], refused when over [limit].
  Future<Uint8List> _record(int index, int limit) {
    final db = database;
    mobiCheck(
      index >= 0 && index < db.recordCount,
      MobiProblem.truncated,
      'record $index of ${db.recordCount}',
    );
    final length = db.recordLength(index);
    mobiCheck(
      length <= limit,
      MobiProblem.overLimit,
      'record $index is $length bytes',
    );
    return _source.read(db.start(index), length);
  }

  /// The raw bytes of record [index] (an INDX, FDST or other record for the
  /// converters), at most [CompanionTextLimits.maxMobiResourceBytes].
  Future<MobiResult<Uint8List>> readRecord(int index) =>
      _guard(() => _record(index, CompanionTextLimits.maxMobiResourceBytes));

  /// Image [number] (0-based from the primary part's first image record),
  /// or null when there is no such record or it is not a PNG, JPEG or GIF.
  Future<MobiResult<MobiImage?>> readImage(int number) => _guard(() async {
    final first = primary.firstImageRecord;
    if (first == null || number < 0) return null;
    final index = first + number;
    final end = _mobi6 != null && _kf8 != null
        ? _kf8!.recordBase - 1
        : database.recordCount;
    if (index >= end) return null;
    final bytes = await _record(
      index,
      CompanionTextLimits.maxMobiResourceBytes,
    );
    final type = MobiImageType.sniff(bytes);
    if (type == null) return null;
    return MobiImage(
      number: number,
      recordIndex: index,
      type: type,
      bytes: bytes,
    );
  });

  /// Releases the file.
  Future<void> close() => _source.close();

  Future<MobiResult<T>> _guard<T>(Future<T> Function() body) => _protect(body);

  static Future<MobiResult<T>> _protect<T>(Future<T> Function() body) async {
    try {
      return MobiOk(await body());
    } on MobiError catch (e) {
      return MobiFailure(e.problem, e.detail);
    } on ImportIoException catch (e) {
      return MobiFailure(MobiProblem.unreadable, e.message);
    } on Object catch (e) {
      // A reader bug: still a typed refusal, marked for tests and logs.
      return MobiFailure(MobiProblem.corrupt, 'unexpected: $e');
    }
  }
}

/// Opens the file at [path] as a MOBI container (see [MobiContainer.open]).
Future<MobiResult<MobiContainer>> openMobiContainer(
  ImportFileSystem fileSystem,
  String path,
) => MobiContainer.open(fileSystem, path);

/// The link-time check of a MOBI: refuses an unsupported compression or
/// text encoding with [MobiProblem.unsupportedCompression] or
/// [MobiProblem.unsupportedEncoding] (spec scenario "Undecodable MOBI"),
/// reading only the headers [probeMobiHeader] reads. DRM is the DRM check's
/// (`checkMobiDrm`); structure and decompression are checked when the book
/// is converted. Returns null when the file may go on. Never throws.
Future<MobiFailure<void>?> checkMobiSupported(
  ImportFileSystem fileSystem,
  String path,
) async {
  ChunkReader? reader;
  try {
    final info = await fileSystem.stat(path);
    if (info == null || !info.isFile) {
      return const MobiFailure(MobiProblem.unreadable, 'file missing');
    }
    reader = await fileSystem.openRead(path);
    final probe = await probeMobiHeader(MobiFileSource(reader, info.sizeBytes));
    if (MobiCompression.of(probe.compression) == null) {
      return MobiFailure(
        MobiProblem.unsupportedCompression,
        'compression ${probe.compression}',
      );
    }
    final encoding = probe.textEncoding;
    if (encoding != null && MobiTextEncoding.of(encoding) == null) {
      return MobiFailure(
        MobiProblem.unsupportedEncoding,
        'text encoding $encoding',
      );
    }
    return null;
  } on MobiError catch (e) {
    return MobiFailure(e.problem, e.detail);
  } on ImportIoException catch (e) {
    return MobiFailure(MobiProblem.unreadable, e.message);
  } on Object catch (e) {
    return MobiFailure(MobiProblem.unreadable, '$e');
  } finally {
    if (reader != null) {
      try {
        await reader.close();
      } on Object {
        // Best effort.
      }
    }
  }
}
