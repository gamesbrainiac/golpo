import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/chapters/byte_source.dart';
import 'package:golpo_core/library/chapters/vorbis_chapters.dart'
    show parseChapterTime;
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

/// Golden chapter lists of the ffmpeg-made fixtures (see
/// `test/fixtures/audio/generate-chapters.sh`): (title, start ms); each
/// chapter ends where the next starts and the last at the file duration.
const _hobbit = [
  ('An Unexpected Party', 0),
  ('Roast Mutton', 1000),
  ('A Short Rest', 2250),
];

final _golden = <String, List<(String, int)>>{
  'chapters.m4b': _hobbit,
  'chapters.mp3': _hobbit,
  'chapters-v23.mp3': [
    ('An Unexpected Party', 0),
    ('Chapter 2', 1000),
    ('A Short Rest', 2250),
  ],
  'chapters.flac': _hobbit,
  'chapters.opus': _hobbit,
};

List<(String, int, int)> _rows(List<EmbeddedChapter> chapters) => [
  for (final c in chapters)
    (c.title, c.start.inMilliseconds, c.end.inMilliseconds),
];

List<(String, int, int)> _expected(List<(String, int)> golden, int totalMs) => [
  for (var i = 0; i < golden.length; i++)
    (
      golden[i].$1,
      golden[i].$2,
      i + 1 < golden.length ? golden[i + 1].$2 : totalMs,
    ),
];

List<(String, int)> _raw(List<RawChapter> chapters) => [
  for (final c in chapters) (c.title, c.startMs),
];

void main() {
  group('golden chapter lists per format', () {
    for (final entry in _golden.entries) {
      test(entry.key, () async {
        final path = '$_audioDir/${entry.key}';
        final metadata = await const TagMetadataReader().read(path);
        expect(
          _rows(metadata.chapters),
          _expected(entry.value, metadata.duration.inMilliseconds),
        );
        expect(
          readEmbeddedChapters(path, metadata.format, metadata.duration),
          metadata.chapters,
        );
      });
    }

    test('files without chapters have none', () async {
      for (final name in [
        'tagged.mp3',
        'tagged.m4b',
        'tagged.opus',
        'tagged.flac',
        'tagged.wav',
        'tagged.aac',
        'cover-large.m4b',
      ]) {
        final metadata = await const TagMetadataReader().read(
          '$_audioDir/$name',
        );
        expect(metadata.chapters, isEmpty, reason: name);
      }
    });
  });

  group('MP4', () {
    test('prefers the chapter track over chpl', () {
      final file = _Mp4(
        track: [('Track one', 0), ('Track two', 1500)],
        chpl: [('Nero one', 0), ('Nero two', 2000)],
      ).build();
      expect(_raw(readRawChapters(file, AudioFormat.m4b)), [
        ('Track one', 0),
        ('Track two', 1500),
      ]);
    });

    test('reads chpl when there is no chapter track', () {
      final file = _Mp4(chpl: [('Nero one', 0), ('Nero two', 2000)]).build();
      expect(_raw(readRawChapters(file, AudioFormat.m4a)), [
        ('Nero one', 0),
        ('Nero two', 2000),
      ]);
    });

    test('reads a version 0 chpl without the reserved bytes', () {
      final file = _Mp4(
        chpl: [('Zero', 0), ('One', 500)],
        chplVersion: 0,
      ).build();
      expect(_raw(readRawChapters(file, AudioFormat.m4b)), [
        ('Zero', 0),
        ('One', 500),
      ]);
    });

    test('reads moov at the end, co64 offsets and 64-bit atom sizes', () {
      final file = _Mp4(
        track: [('A', 0), ('B', 1000), ('C', 2500)],
        moovFirst: false,
        co64: true,
        largeMdat: true,
      ).build();
      expect(_raw(readRawChapters(file, AudioFormat.m4b)), [
        ('A', 0),
        ('B', 1000),
        ('C', 2500),
      ]);
    });

    test('converts the text track timescale and reads UTF-16 samples', () {
      final file = _Mp4(
        track: [('Één', 0), ('Twee', 1500)],
        timescale: 600,
        utf16: true,
      ).build();
      expect(_raw(readRawChapters(file, AudioFormat.m4b)), [
        ('Één', 0),
        ('Twee', 1500),
      ]);
    });

    test('samples spread over several chunks', () {
      final file = _Mp4(
        track: [('A', 0), ('B', 1000), ('C', 2000), ('D', 3000), ('E', 4000)],
        samplesPerChunk: 2,
      ).build();
      expect(_raw(readRawChapters(file, AudioFormat.m4b)).map((c) => c.$1), [
        'A',
        'B',
        'C',
        'D',
        'E',
      ]);
    });
  });

  group('ID3', () {
    test('a CTOC selects and orders the CHAP frames it lists', () {
      final tag = _id3(4, [
        _chapFrame(4, 'c0', 0, 'Zero'),
        _chapFrame(4, 'c1', 1000, 'Not listed'),
        _chapFrame(4, 'c2', 2000, 'Two'),
        _frame(4, 'CTOC', [
          ...latin1.encode('toc'),
          0,
          0x03,
          2,
          ...latin1.encode('c2'),
          0,
          ...latin1.encode('c0'),
          0,
        ]),
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [
        ('Two', 2000),
        ('Zero', 0),
      ]);
    });

    test('without a CTOC every CHAP frame counts, in tag order', () {
      final tag = _id3(3, [
        _chapFrame(3, 'b', 2000, 'Second'),
        _chapFrame(3, 'a', 0, 'First'),
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [
        ('Second', 2000),
        ('First', 0),
      ]);
    });

    test('undoes ID3v2.3 tag-level unsynchronisation', () {
      final tag = _id3(3, [
        _frame(3, 'TIT2', [0, ...latin1.encode('Book')]),
        _chapFrame(3, 'c0', 0, 'Cafÿ', encoding: 0),
        _chapFrame(3, 'c1', 0x00ff00ff, 'ÿÿ'),
      ], unsync: true);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [
        ('Cafÿ', 0),
        ('ÿÿ', 0x00ff00ff),
      ]);
    });

    test('undoes ID3v2.4 frame unsynchronisation and data length', () {
      final tag = _id3(4, [
        _chapFrame(4, 'c0', 0x00ff00ff, 'ÿ', frameUnsync: true),
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [('ÿ', 0x00ff00ff)]);
    });

    test('reads ID3v2.4 frames whose sizes are not syncsafe', () {
      final tag = _id3(4, [
        _frame(4, 'TXXX', List.filled(300, 0x41), plainSize: true),
        _chapFrame(4, 'c0', 500, 'After a big frame'),
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [
        ('After a big frame', 500),
      ]);
    });

    test('skips an extended header', () {
      for (final version in [3, 4]) {
        final tag = _id3(version, [
          _chapFrame(version, 'c0', 0, 'Only'),
        ], extendedHeader: true);
        expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [
          ('Only', 0),
        ], reason: 'v2.$version');
      }
    });

    test('decodes UTF-16 and UTF-8 titles; a missing TIT2 is untitled', () {
      final tag = _id3(4, [
        _chapFrame(4, 'a', 0, 'Ünïcode', encoding: 1),
        _chapFrame(4, 'b', 1000, 'Ελληνικά', encoding: 3),
        _chapFrame(4, 'c', 2000, null),
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [
        ('Ünïcode', 0),
        ('Ελληνικά', 1000),
        ('', 2000),
      ]);
    });
  });

  group('Vorbis comments', () {
    test('FLAC chapters by index, untitled and malformed entries', () {
      final file = _flac([
        'TITLE=Book',
        'CHAPTER003=00:00:02.5',
        'chapter003name=Third',
        'CHAPTER001=00:00:00.000',
        'CHAPTER001NAME=First',
        'CHAPTER002=00:00:01.000',
        'CHAPTER004=not a time',
        'CHAPTER004NAME=Dropped',
        'METADATA_BLOCK_PICTURE=${'x' * 50000}',
      ]);
      expect(_raw(readRawChapters(file, AudioFormat.flac)), [
        ('First', 0),
        ('', 1000),
        ('Third', 2500),
      ]);
    });

    test('FLAC after a leading ID3v2 tag', () {
      final flac = _flac(['CHAPTER001=00:01:00.000', 'CHAPTER001NAME=One']);
      final id3 = _id3(4, [
        _frame(4, 'TIT2', [3, ...utf8.encode('x')]),
      ]);
      final file = MemoryByteSource(
        Uint8List.fromList([
          ..._bytes(id3).sublist(0, id3.length - 64),
          ..._bytes(flac),
        ]),
      );
      expect(_raw(readRawChapters(file, AudioFormat.flac)), [('One', 60000)]);
    });

    test('an OpusTags packet that spans pages', () {
      final file = _opus([
        'CHAPTER000=00:00:00.000',
        'CHAPTER000NAME=Start',
        'COMMENT=${'y' * 70000}',
        'CHAPTER001=01:02:03.456',
        'CHAPTER001NAME=Later',
      ]);
      expect(_raw(readRawChapters(file, AudioFormat.opus)), [
        ('Start', 0),
        ('Later', 3723456),
      ]);
    });

    test('chapter times', () {
      expect(parseChapterTime('00:00:00.000'), 0);
      expect(parseChapterTime('01:02:03.456'), 3723456);
      expect(parseChapterTime('1:02:03'), 3723000);
      expect(parseChapterTime('00:00:01.5'), 1500);
      expect(parseChapterTime('00:00:01.123456789'), 1123);
      expect(parseChapterTime('100:00:00.000'), 360000000);
      expect(parseChapterTime(' 00:00:01.000 '), 1000);
      for (final bad in [
        '',
        '00:60:00',
        '00:00:60',
        '1:2',
        'a:b:c',
        '-1:00:00',
      ]) {
        expect(parseChapterTime(bad), isNull, reason: bad);
      }
    });
  });

  group('normalisation', () {
    test('sorts, drops duplicates and out-of-range starts, derives ends', () {
      final chapters = normaliseChapters(const [
        RawChapter(2000, 'C'),
        RawChapter(0, 'A'),
        RawChapter(1000, 'B'),
        RawChapter(1000, 'B again'),
        RawChapter(5000, 'At the end'),
        RawChapter(9000, 'Beyond'),
        RawChapter(-1, 'Negative'),
      ], const Duration(seconds: 5));
      expect(_rows(chapters), [
        ('A', 0, 1000),
        ('B', 1000, 2000),
        ('C', 2000, 5000),
      ]);
    });

    test('blank and invalid titles become "Chapter N"; titles are cleaned', () {
      final chapters = normaliseChapters([
        const RawChapter(0, '  '),
        const RawChapter(1, '  Tabs\tand\nnewlines  '),
        const RawChapter(2, 'Bad \u{FFFD} bytes'),
        RawChapter(3, String.fromCharCode(0xD800)),
        RawChapter(4, 'x' * 2000),
      ], const Duration(seconds: 1));
      expect(chapters.map((c) => c.title).take(4), [
        'Chapter 1',
        'Tabs and newlines',
        'Chapter 3',
        'Chapter 4',
      ]);
      expect(chapters[4].title, 'x' * maxTitleLength);
    });

    test('keeps a late first chapter as declared', () {
      expect(
        _rows(
          normaliseChapters(const [
            RawChapter(500, 'Late'),
          ], const Duration(seconds: 1)),
        ),
        [('Late', 500, 1000)],
      );
    });

    test('caps the chapter count', () {
      final chapters = normaliseChapters([
        for (var i = 0; i < maxChapters + 50; i++) RawChapter(i, 'c$i'),
      ], const Duration(hours: 1));
      expect(chapters, hasLength(maxChapters));
    });

    test('a file without duration has no chapters', () {
      expect(
        normaliseChapters(const [RawChapter(0, 'A')], Duration.zero),
        isEmpty,
      );
    });
  });

  group('hostile input gives no chapters, never an error', () {
    late Directory temp;
    setUpAll(() => temp = Directory.systemTemp.createTempSync('golpo_chap_'));
    tearDownAll(() => temp.deleteSync(recursive: true));

    List<EmbeddedChapter> read(List<int> bytes, AudioFormat format) {
      final file = File('${temp.path}/f.${format.name}')
        ..writeAsBytesSync(bytes);
      return readEmbeddedChapters(file.path, format, const Duration(hours: 1));
    }

    test('missing, empty and garbage files', () {
      final garbage = List<int>.generate(4096, (i) => (i * 131 + 17) & 0xFF);
      for (final format in AudioFormat.values) {
        expect(
          readEmbeddedChapters(
            '${temp.path}/missing.${format.name}',
            format,
            const Duration(seconds: 1),
          ),
          isEmpty,
        );
        expect(read(const [], format), isEmpty, reason: format.name);
        expect(read(garbage, format), isEmpty, reason: format.name);
      }
    });

    test('MP4 atoms that are too small, too large or zero-sized', () {
      // An atom smaller than its header.
      expect(
        read([0, 0, 0, 4, ...ascii.encode('moov')], AudioFormat.m4b),
        isEmpty,
      );
      // moov declaring more bytes than the file has.
      expect(
        read([
          0,
          0,
          0x10,
          0,
          ...ascii.encode('moov'),
          0,
          0,
          0,
          0,
        ], AudioFormat.m4b),
        isEmpty,
      );
      // A 64-bit size with the top bit set.
      expect(
        read([
          0, 0, 0, 1, ...ascii.encode('moov'), //
          0xFF, 0, 0, 0, 0, 0, 0, 0,
        ], AudioFormat.m4b),
        isEmpty,
      );
      // Zero-sized atoms (to end of file) at every level end the walk.
      expect(
        read([
          0, 0, 0, 0, ...ascii.encode('moov'), //
          0, 0, 0, 0, ...ascii.encode('trak'),
          0, 0, 0, 0, ...ascii.encode('free'),
        ], AudioFormat.m4b),
        isEmpty,
      );
    });

    test('MP4 tables pointing outside the file or declaring huge counts', () {
      final ok = _Mp4(track: [('A', 0), ('B', 1000)]);
      expect(
        read(_bytes((ok..chunkOffsetShift = 1 << 30).build()), AudioFormat.m4b),
        isEmpty,
      );
      final huge = _Mp4(track: [('A', 0), ('B', 1000)])..hugeCounts = true;
      // Counts are bounded by the bytes present, so the real entries remain.
      expect(_raw(readRawChapters(huge.build(), AudioFormat.m4b)), [
        ('A', 0),
        ('B', 1000),
      ]);
    });

    test(
      'a chpl whose count exceeds its entries keeps the entries present',
      () {
        final file = _Mp4(chpl: [('One', 0)])..chplCount = 255;
        expect(_raw(readRawChapters(file.build(), AudioFormat.m4b)), [
          ('One', 0),
        ]);
      },
    );

    test('ID3 sizes beyond the tag or the file', () {
      // Tag size larger than the file.
      expect(
        read([
          ...ascii.encode('ID3'),
          4,
          0,
          0,
          0x7F,
          0x7F,
          0x7F,
          0x7F,
        ], AudioFormat.mp3),
        isEmpty,
      );
      // A frame running past the tag ends the walk; earlier chapters stay.
      final tag = _id3(4, [
        _chapFrame(4, 'c0', 0, 'Kept'),
        [...ascii.encode('CHAP'), 0x7F, 0x7F, 0x7F, 0x7F, 0, 0],
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [('Kept', 0)]);
      // A CHAP frame with no element id terminator is skipped.
      final broken = _id3(4, [
        _frame(4, 'CHAP', List.filled(20, 0x41)),
        _chapFrame(4, 'c1', 10, 'Good'),
      ]);
      expect(_raw(readRawChapters(broken, AudioFormat.mp3)), [('Good', 10)]);
    });

    test('ID3 with more CHAP frames than the cap', () {
      final tag = _id3(4, [
        for (var i = 0; i < maxChapters + 5; i++) _chapFrame(4, 'c$i', i, ''),
      ]);
      expect(readRawChapters(tag, AudioFormat.mp3), hasLength(maxChapters));
    });

    test('CTOC cycles and dangling children', () {
      final tag = _id3(4, [
        _chapFrame(4, 'c0', 0, 'Zero'),
        _frame(4, 'CTOC', [
          ...latin1.encode('t1'), 0, 0x03, 3, //
          ...latin1.encode('t2'), 0,
          ...latin1.encode('missing'), 0,
          ...latin1.encode('c0'), 0,
        ]),
        _frame(4, 'CTOC', [
          ...latin1.encode('t2'), 0, 0x00, 1, //
          ...latin1.encode('t1'), 0,
        ]),
      ]);
      expect(_raw(readRawChapters(tag, AudioFormat.mp3)), [('Zero', 0)]);
    });

    test('Vorbis comment lengths beyond the block', () {
      final flac = _bytes(_flac(['CHAPTER001=00:00:01.000']));
      // Corrupt the comment count to a huge value: the reads run out first.
      const countAt = 4 + 4 + 34 + 4 + 4 + 5; // 5: 'golpo'.
      final huge = Uint8List.fromList(flac)
        ..setRange(countAt, countAt + 4, [0xFF, 0xFF, 0xFF, 0x7F]);
      expect(read(huge, AudioFormat.flac), isEmpty);
      // A comment length of nearly 4 GB.
      final long = Uint8List.fromList(flac)
        ..setRange(countAt + 4, countAt + 8, [0xF0, 0xFF, 0xFF, 0xFF]);
      expect(read(long, AudioFormat.flac), isEmpty);
    });

    test('Ogg pages cut short or without an end to the comment packet', () {
      final opus = _bytes(
        _opus(['CHAPTER001=00:00:01.000', 'X=${'z' * 70000}']),
      );
      expect(
        read(opus.sublist(0, opus.length - 100), AudioFormat.opus),
        isEmpty,
      );
      expect(read(opus.sublist(0, 200), AudioFormat.opus), isEmpty);
    });

    test('random corruption of every fixture fails only as malformed', () {
      final random = Random(217);
      for (final name in _golden.keys) {
        final original = File('$_audioDir/$name').readAsBytesSync();
        final format = AudioFormat.fromExtension(name)!;
        for (var round = 0; round < 300; round++) {
          final bytes = Uint8List.fromList(original);
          for (var i = 0; i < 1 + random.nextInt(8); i++) {
            bytes[random.nextInt(bytes.length)] = random.nextInt(256);
          }
          final cut = random.nextInt(4) == 0
              ? random.nextInt(bytes.length)
              : bytes.length;
          final src = MemoryByteSource(Uint8List.sublistView(bytes, 0, cut));
          try {
            final raw = readRawChapters(src, format);
            expect(raw.length, lessThanOrEqualTo(maxChapters));
          } on MalformedChapterData {
            // Expected for damaged structure.
          }
        }
      }
    });
  });
}

Uint8List _bytes(ByteSource src) => src.read(0, src.length);

// ---- MP4 builder ------------------------------------------------------------

List<int> _u32(int v) => [
  (v >> 24) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 8) & 0xFF,
  v & 0xFF,
];

List<int> _u64(int v) => [..._u32(v >> 32), ..._u32(v & 0xFFFFFFFF)];

List<int> _atom(String type, List<int> body, {bool large = false}) => large
    ? [..._u32(1), ...ascii.encode(type), ..._u64(16 + body.length), ...body]
    : [..._u32(8 + body.length), ...ascii.encode(type), ...body];

List<int> _full(String type, int version, List<int> body) =>
    _atom(type, [version, 0, 0, 0, ...body]);

/// A small MP4 with an audio track, an optional chapter text track (track 2,
/// referenced by the audio track) and an optional Nero chpl atom.
final class _Mp4 {
  _Mp4({
    this.track,
    this.chpl,
    this.chplVersion = 1,
    this.moovFirst = true,
    this.co64 = false,
    this.largeMdat = false,
    this.timescale = 1000,
    this.utf16 = false,
    this.samplesPerChunk = 1,
  });

  final List<(String, int)>? track;
  final List<(String, int)>? chpl;
  final int chplVersion;
  final bool moovFirst;
  final bool co64;
  final bool largeMdat;
  final int timescale;
  final bool utf16;
  final int samplesPerChunk;
  int chunkOffsetShift = 0;
  bool hugeCounts = false;
  int? chplCount;

  List<int> _sample(String text) {
    final body = utf16
        ? [
            0xFE,
            0xFF,
            for (final u in text.codeUnits) ...[u >> 8, u & 0xFF],
          ]
        : utf8.encode(text);
    return [(body.length >> 8) & 0xFF, body.length & 0xFF, ...body];
  }

  ByteSource build() {
    final samples = [
      for (final (t, _) in track ?? const <(String, int)>[]) _sample(t),
    ];
    final ftyp = _atom('ftyp', [...ascii.encode('M4B '), ..._u32(0)]);
    final payload = [for (final s in samples) ...s];
    final mdatHeader = largeMdat ? 16 : 8;
    final mdat = _atom('mdat', payload, large: largeMdat);
    var moov = _moov(samples, 0);
    final dataStart = moovFirst
        ? ftyp.length + moov.length + mdatHeader
        : ftyp.length + mdatHeader;
    moov = _moov(samples, dataStart);
    final bytes = moovFirst
        ? [...ftyp, ...moov, ...mdat]
        : [...ftyp, ...mdat, ...moov];
    return MemoryByteSource(Uint8List.fromList(bytes));
  }

  List<int> _moov(List<List<int>> samples, int dataStart) {
    final hasTrack = track != null;
    final audio = _atom('trak', [
      ..._full('tkhd', 0, [
        ..._u32(0),
        ..._u32(0),
        ..._u32(1),
        ...List.filled(68, 0),
      ]),
      if (hasTrack) ..._atom('tref', _atom('chap', _u32(2))),
      ..._atom('mdia', [
        ..._full('mdhd', 0, [
          ..._u32(0),
          ..._u32(0),
          ..._u32(44100),
          ..._u32(0),
          0,
          0,
          0,
          0,
        ]),
        ..._full('hdlr', 0, [
          ..._u32(0),
          ...ascii.encode('soun'),
          ...List.filled(13, 0),
        ]),
      ]),
    ]);
    final trak = hasTrack ? _textTrak(samples, dataStart) : const <int>[];
    final udta = chpl == null ? const <int>[] : _atom('udta', _chpl());
    return _atom('moov', [
      ..._full('mvhd', 0, List.filled(96, 0)),
      ...audio,
      ...trak,
      ...udta,
    ]);
  }

  List<int> _textTrak(List<List<int>> samples, int dataStart) {
    final n = samples.length;
    final starts = [for (final (_, ms) in track!) ms * timescale ~/ 1000];
    final stts = <int>[];
    for (var i = 0; i < n; i++) {
      final next = i + 1 < n ? starts[i + 1] : starts[i] + timescale;
      stts.addAll([..._u32(1), ..._u32(next - starts[i])]);
    }
    final chunks = (n + samplesPerChunk - 1) ~/ samplesPerChunk;
    final offsets = <int>[];
    var offset = dataStart + chunkOffsetShift;
    for (var c = 0; c < chunks; c++) {
      offsets.add(offset);
      for (
        var s = c * samplesPerChunk;
        s < min(n, (c + 1) * samplesPerChunk);
        s++
      ) {
        offset += samples[s].length;
      }
    }
    final count = hugeCounts ? 0x7FFFFFFF : n;
    final stbl = _atom('stbl', [
      ..._full('stsd', 0, _u32(0)),
      ..._full('stts', 0, [..._u32(count), ...stts]),
      ..._full('stsc', 0, [
        ..._u32(1),
        ..._u32(1),
        ..._u32(samplesPerChunk),
        ..._u32(1),
      ]),
      ..._full('stsz', 0, [
        ..._u32(0),
        ..._u32(count),
        for (final s in samples) ..._u32(s.length),
      ]),
      if (co64)
        ..._full('co64', 0, [
          ..._u32(chunks),
          for (final o in offsets) ..._u64(o),
        ])
      else
        ..._full('stco', 0, [
          ..._u32(chunks),
          for (final o in offsets) ..._u32(o),
        ]),
    ]);
    return _atom('trak', [
      ..._full('tkhd', 0, [
        ..._u32(0),
        ..._u32(0),
        ..._u32(2),
        ...List.filled(68, 0),
      ]),
      ..._atom('mdia', [
        ..._full('mdhd', 0, [
          ..._u32(0),
          ..._u32(0),
          ..._u32(timescale),
          ..._u32(0),
          0,
          0,
          0,
          0,
        ]),
        ..._full('hdlr', 0, [
          ..._u32(0),
          ...ascii.encode('text'),
          ...List.filled(13, 0),
        ]),
        ..._atom('minf', stbl),
      ]),
    ]);
  }

  List<int> _chpl() {
    final entries = chpl!;
    return _full('chpl', chplVersion, [
      if (chplVersion > 0) ..._u32(0),
      chplCount ?? entries.length,
      for (final (title, ms) in entries) ...[
        ..._u64(ms * 10000),
        utf8.encode(title).length,
        ...utf8.encode(title),
      ],
    ]);
  }
}

// ---- ID3 builder ------------------------------------------------------------

List<int> _syncsafe(int v) => [
  (v >> 21) & 0x7F,
  (v >> 14) & 0x7F,
  (v >> 7) & 0x7F,
  v & 0x7F,
];

List<int> _unsync(List<int> bytes) => [
  for (final b in bytes) ...(b == 0xFF ? [0xFF, 0x00] : [b]),
];

List<int> _frame(
  int version,
  String id,
  List<int> body, {
  bool plainSize = false,
  int formatFlags = 0,
}) {
  final size = version == 4 && !plainSize
      ? _syncsafe(body.length)
      : _u32(body.length);
  return [...ascii.encode(id), ...size, 0, formatFlags, ...body];
}

List<int> _titleFrame(int version, String title, int encoding) {
  final text = switch (encoding) {
    0 => [...latin1.encode(title), 0],
    1 => [
      0xFF,
      0xFE,
      for (final u in title.codeUnits) ...[u & 0xFF, u >> 8],
      0,
      0,
    ],
    _ => [...utf8.encode(title), 0],
  };
  return _frame(version, 'TIT2', [encoding, ...text]);
}

List<int> _chapFrame(
  int version,
  String id,
  int startMs,
  String? title, {
  int encoding = 3,
  bool frameUnsync = false,
}) {
  final body = [
    ...latin1.encode(id),
    0,
    ..._u32(startMs),
    ..._u32(startMs + 1),
    ..._u32(0xFFFFFFFF),
    ..._u32(0xFFFFFFFF),
    if (title != null) ..._titleFrame(version, title, encoding),
  ];
  if (!frameUnsync) return _frame(version, 'CHAP', body);
  final encoded = _unsync(body);
  // Unsynchronisation (0x02) with a data length indicator (0x01).
  return _frame(version, 'CHAP', [
    ..._syncsafe(body.length),
    ...encoded,
  ], formatFlags: 0x03);
}

ByteSource _id3(
  int version,
  List<List<int>> frames, {
  bool unsync = false,
  bool extendedHeader = false,
}) {
  final ext = !extendedHeader
      ? const <int>[]
      : version == 4
      ? [..._syncsafe(6), 1, 0]
      : [..._u32(6), 0, 0, 0, 0, 0, 0];
  var body = [...ext, for (final f in frames) ...f, ...List.filled(16, 0)];
  if (unsync) body = _unsync(body);
  final flags = (unsync ? 0x80 : 0) | (extendedHeader ? 0x40 : 0);
  // 64 bytes of stand-in audio follow the tag.
  final audio = List.filled(64, 0xAA);
  return MemoryByteSource(
    Uint8List.fromList([
      ...ascii.encode('ID3'),
      version,
      0,
      flags,
      ..._syncsafe(body.length),
      ...body,
      ...audio,
    ]),
  );
}

// ---- Vorbis comment builders ------------------------------------------------

List<int> _le32(int v) => [
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];

List<int> _vorbisComments(List<String> comments) {
  final vendor = utf8.encode('golpo');
  return [
    ..._le32(vendor.length),
    ...vendor,
    ..._le32(comments.length),
    for (final c in comments) ...[
      ..._le32(utf8.encode(c).length),
      ...utf8.encode(c),
    ],
  ];
}

ByteSource _flac(List<String> comments) {
  final block = _vorbisComments(comments);
  return MemoryByteSource(
    Uint8List.fromList([
      ...ascii.encode('fLaC'),
      0x00, 0, 0, 34, ...List.filled(34, 0), // STREAMINFO.
      0x84, (block.length >> 16) & 0xFF, (block.length >> 8) & 0xFF,
      block.length & 0xFF, ...block,
      ...List.filled(32, 0xAA), // Frames.
    ]),
  );
}

/// An Ogg Opus stream: OpusHead, OpusTags (laced over pages of at most
/// 40 segments, so a long packet spans several pages), one audio packet.
ByteSource _opus(List<String> comments) {
  final head = [
    ...ascii.encode('OpusHead'),
    1,
    1,
    0,
    0,
    ..._le32(48000),
    0,
    0,
    0,
  ];
  final tags = [...ascii.encode('OpusTags'), ..._vorbisComments(comments)];
  final out = <int>[];
  var sequence = 0;
  void page(List<int> lacing, List<int> data, int type) {
    out.addAll([
      ...ascii.encode('OggS'), 0, type, ...List.filled(8, 0), //
      ..._le32(0x1234), ..._le32(sequence++), ..._le32(0),
      lacing.length, ...lacing, ...data,
    ]);
  }

  List<int> lace(int length) => [
    ...List.filled(length ~/ 255, 255),
    length % 255,
  ];

  page(lace(head.length), head, 0x02);
  final lacing = lace(tags.length);
  var at = 0;
  for (var i = 0; i < lacing.length; i += 40) {
    final part = lacing.sublist(i, min(i + 40, lacing.length));
    final size = part.fold(0, (a, b) => a + b);
    page(part, tags.sublist(at, at + size), i == 0 ? 0 : 0x01);
    at += size;
  }
  page(lace(10), List.filled(10, 0xAA), 0x04);
  return MemoryByteSource(Uint8List.fromList(out));
}
