// The narrator, series and ISBN the tag reader finds in MP3 and M4B files
// (complete-book-details task 2.3).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/chapters/byte_source.dart';
import 'package:golpo_core/library/mp4_text_tags.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;

final _audioDir =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio';

Uint8List _u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.big);

Uint8List _cat(List<List<int>> parts) =>
    Uint8List.fromList([for (final p in parts) ...p]);

Uint8List _atom(String type, List<int> body) => _cat([
  _u32(body.length + 8),
  [for (final c in type.codeUnits) c],
  body,
]);

Uint8List _data(String text) =>
    _atom('data', [..._u32(1), ..._u32(0), ...utf8.encode(text)]);

Uint8List _intData(int value) =>
    _atom('data', [..._u32(21), ..._u32(0), ..._u32(value).sublist(2)]);

Uint8List _text(String type, String text) => _atom(type, _data(text));

Uint8List _freeform(String name, String text) => _atom('----', [
  ..._atom('mean', [..._u32(0), ...utf8.encode('com.apple.iTunes')]),
  ..._atom('name', [..._u32(0), ...utf8.encode(name)]),
  ..._data(text),
]);

Uint8List _mp4(List<Uint8List> items) => _cat([
  _atom('ftyp', utf8.encode('M4B \u0000\u0000\u0000\u0000')),
  _atom('moov', [
    ..._atom('udta', [
      ..._atom('meta', [..._u32(0), ..._atom('ilst', _cat(items))]),
    ]),
  ]),
]);

Mp4TextTags _read(Uint8List bytes) => readMp4TextTags(MemoryByteSource(bytes));

// An ID3v2.3 frame.
Uint8List _frame(String id, List<int> body) => _cat([
  id.codeUnits,
  _u32(body.length),
  [0, 0],
  body,
]);

Uint8List _txxx(String description, String value) => _frame('TXXX', [
  0,
  ...latin1.encode(description),
  0,
  ...latin1.encode(value),
]);

Uint8List _tcom(String value) => _frame('TCOM', [0, ...latin1.encode(value)]);

/// An MP3 made of [frames] as its ID3v2.3 tag and the audio of a fixture.
Uint8List _mp3(List<Uint8List> frames) {
  final fixture = File('$_audioDir/untagged.mp3').readAsBytesSync();
  final tag = _cat(frames);
  final size = tag.length;
  final header = [
    ...'ID3'.codeUnits,
    3,
    0,
    0,
    (size >> 21) & 0x7F,
    (size >> 14) & 0x7F,
    (size >> 7) & 0x7F,
    size & 0x7F,
  ];
  return _cat([header, tag, fixture]);
}

void main() {
  group('M4B tags', () {
    test('narrator, series with its number and ISBN', () {
      final tags = _read(
        _mp4([
          _text('\u00A9nam', 'Title'),
          _text('\u00A9nrt', 'Ann Reader'),
          _freeform('SERIES', 'Saga'),
          _freeform('SERIES-PART', '2'),
          _freeform('ISBN', '978-0-306-40615-7'),
        ]),
      );
      expect(tags.narrator, 'Ann Reader');
      expect(tags.series, 'Saga');
      expect(tags.seriesNumber, '2');
      expect(tags.isbn, '978-0-306-40615-7');
    });

    test('Apple movement tags name the series; the composer the narrator', () {
      final tags = _read(
        _mp4([
          _text('\u00A9wrt', 'Bo Voice'),
          _text('\u00A9mvn', 'Saga'),
          _atom('\u00A9mvi', _intData(3)),
        ]),
      );
      expect(tags.narrator, 'Bo Voice');
      expect(tags.series, 'Saga');
      expect(tags.seriesNumber, '3');
      expect(tags.isbn, isNull);
    });

    test('a file without such tags, or with damaged ones, gives none', () {
      expect(_read(_mp4([_text('\u00A9nam', 'Title')])).narrator, isNull);
      final damaged = _mp4([_text('\u00A9nrt', 'Ann')]);
      final cut = Uint8List.sublistView(damaged, 0, damaged.length - 3);
      expect(_read(cut).narrator, isNull);
      expect(_read(Uint8List(0)).series, isNull);
    });

    test('a real m4b without such tags reads as before', () async {
      final read = await const TagMetadataReader().read(
        '$_audioDir/tagged.m4b',
      );
      expect(read.isbn, isNull);
      expect(read.series, isNull);
    });
  });

  group('MP3 tags', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('golpo_tags_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<AudioMetadata> readOf(List<Uint8List> frames) {
      final file = File('${tmp.path}/book.mp3')..writeAsBytesSync(_mp3(frames));
      return const TagMetadataReader().read(file.path);
    }

    test('composer, series with its number and ISBN', () async {
      final tags = await readOf([
        _tcom('Ann Reader'),
        _txxx('Series', 'Saga'),
        _txxx('SERIES-PART', '2'),
        _txxx('ISBN', '978-0-306-40615-7'),
      ]);
      expect(tags.narrator, 'Ann Reader');
      expect(tags.series, 'Saga');
      expect(tags.seriesNumber, '2');
      expect(tags.isbn, '978-0-306-40615-7');
    });

    test('a file without them has none', () async {
      final tags = await readOf([_tcom('Ann Reader')]);
      expect(tags.series, isNull);
      expect(tags.isbn, isNull);
    });
  });

  group('details of a book from its tags', () {
    AudioMetadata part({String? narrator, String? series, String? isbn}) =>
        AudioMetadata(
          format: AudioFormat.mp3,
          duration: const Duration(seconds: 1),
          narrator: narrator,
          series: series,
          isbn: isbn,
        );

    test('several narrators are split', () {
      final values = fileDetailsOf([part(narrator: 'Ann Reader; Bo Voice')])!;
      expect(values.narrators, ['Ann Reader', 'Bo Voice']);
      expect(
        fileDetailsOf([part(narrator: 'Ann Reader & Bo Voice')])!.narrators,
        ['Ann Reader', 'Bo Voice'],
      );
    });

    test('nothing in the tags is nothing', () {
      expect(fileDetailsOf([part()]), isNull);
      expect(fileDetailsOf(const []), isNull);
    });
  });
}
