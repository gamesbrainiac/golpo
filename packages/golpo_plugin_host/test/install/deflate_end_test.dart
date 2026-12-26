/// The end of a deflate stream (add-plugin-runtime task 1.23): the walker
/// alone, and through the package reader, which refuses a stream that does not
/// end and bytes left over after its end.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/install/deflate_end.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/zip_builder.dart';

/// BTYPE of the first block: 0 stored, 1 fixed, 2 dynamic Huffman.
int _firstBlockType(List<int> stream) => (stream.first >> 1) & 3;

Uint8List _deflate(
  List<int> data, {
  int level = 9,
  int strategy = ZLibOption.strategyDefault,
}) => Uint8List.fromList(
  ZLibEncoder(raw: true, level: level, strategy: strategy).convert(data),
);

/// Each part ends with a sync flush: its own blocks, then an empty stored one.
Uint8List _deflateFlushed(List<List<int>> parts) {
  final filter = RawZLibFilter.deflateFilter(raw: true);
  final out = BytesBuilder();
  void drain({bool flush = true, bool end = false}) {
    while (true) {
      final chunk = filter.processed(flush: flush, end: end);
      if (chunk == null) return;
      out.add(chunk);
    }
  }

  for (final part in parts) {
    filter.process(part, 0, part.length);
    drain();
  }
  drain(end: true);
  return out.takeBytes();
}

int? _end(List<int> stream) =>
    deflateStreamEnd(Uint8List.fromList(stream), 0, stream.length);

/// Text that compresses with matches of many lengths and distances.
Uint8List _text(int length, int seed) {
  final r = Random(seed);
  final words = [
    for (var i = 0; i < 300; i++)
      String.fromCharCodes([
        for (var k = r.nextInt(9) + 1; k > 0; k--) 0x61 + r.nextInt(26),
      ]),
  ];
  final b = StringBuffer();
  while (b.length < length) {
    b.write('${words[r.nextInt(300)]} ');
  }
  return ascii.encode(b.toString().substring(0, length));
}

void main() {
  final random = Random(1);
  final noise = Uint8List.fromList([
    for (var i = 0; i < 70000; i++) random.nextInt(256),
  ]);
  final text = _text(400000, 2);

  /// name: (stream, type of its first block)
  final streams = <String, (Uint8List, int)>{
    'empty file': (_deflate(const []), 1),
    'empty file, stored': (_deflate(const [], level: 0), 0),
    'stored, two blocks': (_deflate(noise, level: 0), 0),
    'fixed Huffman': (
      _deflate(text.sublist(0, 5000), strategy: ZLibOption.strategyFixed),
      1,
    ),
    'dynamic Huffman, one block': (_deflate(text.sublist(0, 5000)), 2),
    'dynamic Huffman, several blocks': (_deflate(text), 2),
    'dynamic Huffman without matches': (
      _deflate(text.sublist(0, 5000), strategy: ZLibOption.strategyHuffmanOnly),
      2,
    ),
    'longest matches': (_deflate(Uint8List(300000)), 2),
    'blocks of every type': (
      _deflateFlushed([
        ascii.encode('short'),
        text.sublist(0, 5000),
        noise.sublist(0, 3000),
        const [1],
      ]),
      1,
    ),
  };

  group('deflateStreamEnd', () {
    for (final MapEntry(key: name, value: (stream, type)) in streams.entries) {
      test('$name: finds the end, and only there', () {
        expect(_firstBlockType(stream), type);
        expect(_end(stream), stream.length);
        expect(_end([...stream, 0]), stream.length);
        expect(_end([...stream, ...stream]), stream.length);
        // Every cut for a short stream, else a sample and the last 64.
        final step = max(1, stream.length ~/ 200);
        for (var cut = 0; cut < stream.length; cut += step) {
          expect(deflateStreamEnd(stream, 0, cut), isNull, reason: '$cut');
        }
        for (var cut = max(0, stream.length - 64); cut < stream.length; cut++) {
          expect(deflateStreamEnd(stream, 0, cut), isNull, reason: '$cut');
        }
      });
    }

    test('reads only between start and end', () {
      final (stream, _) = streams['fixed Huffman']!;
      final framed = Uint8List.fromList([7, 7, 7, ...stream, 9, 9]);
      expect(deflateStreamEnd(framed, 3, 3 + stream.length), 3 + stream.length);
      expect(deflateStreamEnd(framed, 3, 2 + stream.length), isNull);
    });

    final malformed = <String, List<int>>{
      'reserved block type': [0x07, 0, 0, 0],
      'stored length and its check differ': [0x01, 1, 0, 0xFF, 0xFF, 0],
      // 3 bits of header, then the 8 bit codes of symbols 286 and 287.
      'fixed length symbol 286': [0x1B, 0x03, 0, 0, 0],
      'too many length symbols': [0xFD, 0, 0, 0, 0, 0, 0, 0],
      'no code length code': List.filled(40, 0)..[0] = 0x05,
      'over-subscribed code length code': [
        0x05,
        0xE0,
        ...List.filled(40, 0x49),
      ],
      'only ones': List.filled(40, 0xFF),
    };
    for (final MapEntry(key: name, value: stream) in malformed.entries) {
      test('malformed: $name', () {
        expect(_end(stream), isNull);
        expect(
          () => ZLibDecoder(raw: true).convert(stream),
          throwsA(isA<FormatException>()),
          reason: 'the inflater refuses it as well',
        );
      });
    }

    test('5 MB of empty blocks is walked in one bounded pass', () {
      // Stored blocks without content: the most blocks that yield nothing.
      final blocks = Uint8List(5 * 1024 * 1024);
      for (var i = 0; i + 5 <= blocks.length; i += 5) {
        blocks[i + 3] = 0xFF;
        blocks[i + 4] = 0xFF;
      }
      expect(deflateStreamEnd(blocks, 0, blocks.length), isNull);
      final last = (blocks.length ~/ 5 - 1) * 5;
      blocks[last] = 1;
      expect(deflateStreamEnd(blocks, 0, blocks.length), last + 5);
    });
  });

  group('the package reader', () {
    late Directory base;
    setUp(() => base = Directory.systemTemp.createTempSync('deflate_end_'));
    tearDown(() => base.deleteSync(recursive: true));

    Uint8List package(Uint8List bundle, List<int> stream) => buildZip([
      for (final e in packageEntries(bundle: bundle))
        if (e.name == 'plugin.js')
          ZipEntry('plugin.js', bundle, compressedData: stream)
        else
          e,
    ]);

    Future<void> accepts(Uint8List archive, List<int> bundle) async {
      final staged = await ArchiveReader(stagingBase: base).readBytes(archive);
      expect(File(staged.bundle.path).readAsBytesSync(), bundle);
      await staged.discard();
    }

    Future<void> refuses(
      Uint8List archive,
      Object detail, {
      String field = 'plugin.js',
    }) async {
      await expectLater(
        ArchiveReader(stagingBase: base).readBytes(archive),
        throwsA(
          isA<PackageException>()
              .having(
                (e) => e.error.code,
                'code',
                PackageErrorCode.packageUnreadable,
              )
              .having((e) => e.error.field, 'field', field)
              .having(
                (e) => e.error.detail,
                'detail',
                detail is Matcher ? detail : contains(detail),
              ),
        ),
      );
      expect(base.listSync(), isEmpty);
    }

    for (final MapEntry(key: name, value: (stream, _)) in streams.entries) {
      test('$name: whole accepted, cut or with a byte more refused', () async {
        final data = Uint8List.fromList(ZLibDecoder(raw: true).convert(stream));
        await accepts(package(data, stream), data);
        await refuses(
          package(data, stream.sublist(0, stream.length - 1)),
          // Where the last byte also held content, the size check is first.
          matches('does not end|declares'),
        );
        await refuses(
          package(data, [...stream, 0]),
          '1 bytes after its deflate stream',
        );
      });
    }

    test('an empty file without any deflate stream is refused', () async {
      await refuses(package(Uint8List(0), const []), 'does not end');
    });

    test('the manifest, inflated in memory, has the same rule', () async {
      final entries = packageEntries();
      final manifest = entries.firstWhere((e) => e.name == 'manifest.json');
      final whole = deflateRaw(manifest.data);
      for (final (stream, detail) in [
        (whole.sublist(0, whole.length - 1), 'does not end'),
        ([...whole, 1, 2], '2 bytes after'),
      ]) {
        await refuses(
          buildZip([
            for (final e in entries)
              if (e == manifest)
                ZipEntry(e.name, e.data, compressedData: stream)
              else
                e,
          ]),
          detail,
          field: 'manifest.json',
        );
      }
    });

    test('a stream past its declared size is still too large', () async {
      final bundle = utf8.encode(bundleSource);
      final archive = buildZip([
        for (final e in packageEntries(bundle: bundle))
          if (e.name == 'plugin.js')
            ZipEntry(
              'plugin.js',
              bundle,
              compressedData: [...deflateRaw(bundle), 0],
              uncompressedSize: 1,
            )
          else
            e,
      ]);
      await expectLater(
        ArchiveReader(stagingBase: base).readBytes(archive),
        throwsA(
          isA<PackageException>().having(
            (e) => e.error.code,
            'code',
            PackageErrorCode.packageTooLarge,
          ),
        ),
      );
    });

    test('every bundled plugin is accepted, as packed and deflated', () async {
      final nested = Directory('app/assets/plugins');
      final dir = nested.existsSync()
          ? nested
          : Directory('../../app/assets/plugins');
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.golpo'))
          .toList();
      expect(files, isNotEmpty);
      for (final file in files) {
        final staged = await ArchiveReader(stagingBase: base).readFile(file);
        final contents = {
          for (final f in staged.files) f.name: File(f.path).readAsBytesSync(),
        };
        final bundle = contents[staged.bundle.name]!;
        await staged.discard();
        for (final strategy in [
          ZLibOption.strategyDefault,
          ZLibOption.strategyFixed,
        ]) {
          await accepts(
            buildZip([
              for (final MapEntry(:key, :value) in contents.entries)
                ZipEntry(
                  key,
                  value,
                  compressedData: _deflate(value, strategy: strategy),
                ),
            ]),
            bundle,
          );
        }
      }
    });
  });
}
