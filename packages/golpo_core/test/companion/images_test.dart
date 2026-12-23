// EPUB chapter image extraction (add-companion-texts task 2.5; design D3,
// D4, D7, D15; spec "Remote image", "Images").
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../support/epub_convert_support.dart' show ReadRecordingFileSystem;
import '../support/text_reader_fixtures.dart';
import '../support/zip_fixtures.dart';

final _pngHead = [0x89, 0x50, 0x4E, 0x47];

Uint8List _png(int w, int h, {bool noise = false}) {
  final image = img.Image(width: w, height: h, numChannels: 4)
    ..clear(img.ColorRgba8(10, 120, 200, 255));
  if (noise) {
    for (final p in image) {
      p
        ..r = (p.x * 7 + p.y * 3) % 256
        ..g = (p.x * 5) % 256
        ..b = (p.y * 11) % 256;
    }
  }
  return img.encodePng(image);
}

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

/// A PNG whose header claims [w] by [h] over a single pixel of data.
Uint8List _lyingPng(int w, int h) {
  final bytes = _png(1, 1);
  final data = ByteData.sublistView(bytes)
    ..setUint32(16, w)
    ..setUint32(20, h);
  data.setUint32(29, _crc32(bytes.sublist(12, 29)));
  return bytes;
}

/// A GIF whose logical screen claims [w] by [h].
Uint8List _lyingGif(int w, int h) {
  final bytes = img.encodeGif(img.Image(width: 1, height: 1));
  ByteData.sublistView(bytes)
    ..setUint16(6, w, Endian.little)
    ..setUint16(8, h, Endian.little);
  return bytes;
}

Uint8List _jpegWithExif(int w, int h) {
  final image = img.Image(width: w, height: h)
    ..clear(img.ColorRgb8(200, 30, 30))
    ..exif.imageIfd.make = 'SecretCamera';
  return img.encodeJpg(image);
}

Uint8List _pngWithText(int w, int h) {
  final image = img.Image(width: w, height: h)
    ..clear(img.ColorRgb8(1, 2, 3))
    ..textData = {'Comment': 'SECRETNOTE'};
  return img.encodePng(image);
}

Uint8List _animatedGif() {
  final a = img.Image(width: 20, height: 10)..clear(img.ColorRgb8(255, 0, 0));
  final b = img.Image(width: 20, height: 10)..clear(img.ColorRgb8(0, 0, 255));
  a.frameDuration = 100;
  b.frameDuration = 100;
  a.addFrame(b);
  return img.encodeGif(a);
}

/// A 1 by 1 lossless WebP.
final _webp = base64.decode('UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==');

class _Img {
  _Img(this.id, this.href, this.type, this.bytes, {this.alt = ''});
  final String id;
  final String href;
  final String type;
  final List<int> bytes;
  final String alt;
}

class _Run {
  _Run(this.chapters, this.extraction, this.files, this.reads, this.outside);
  final List<TextChapter> chapters;
  final EpubImageExtraction extraction;
  final Map<String, Uint8List> files;
  final List<String> reads;
  final List<String> outside;

  List<TextBlock> get blocks => chapters.single.blocks;
}

Uint8List _epub(
  List<_Img> images, {
  String extraBody = '',
  bool omitFiles = false,
}) => buildZip([
  ZipFixtureEntry('mimetype', ascii.encode('application/epub+zip'), method: 0),
  ZipFixtureEntry(
    'META-INF/container.xml',
    utf8.encode(
      '<?xml version="1.0"?><container version="1.0" '
      'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
      '<rootfile full-path="OEBPS/content.opf" '
      'media-type="application/oebps-package+xml"/></rootfiles></container>',
    ),
  ),
  ZipFixtureEntry(
    'OEBPS/content.opf',
    utf8.encode(
      '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" '
      'version="3.0" unique-identifier="id"><metadata '
      'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">x'
      '</dc:identifier><dc:title>Images</dc:title></metadata><manifest>'
      '<item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>'
      '${[for (final i in images) '<item id="${i.id}" href="${i.href}" media-type="${i.type}"/>'].join()}'
      '</manifest><spine><itemref idref="c1"/></spine></package>',
    ),
  ),
  ZipFixtureEntry(
    'OEBPS/c1.xhtml',
    utf8.encode(
      '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml">'
      '<head><title>One</title></head><body><p>Text.</p>'
      '${[for (final i in images) '<p><img src="${i.href}" alt="${const HtmlEscape(HtmlEscapeMode.attribute).convert(i.alt)}"/></p>'].join()}'
      '$extraBody</body></html>',
    ),
  ),
  for (final i in images)
    if (!i.href.startsWith('..') && !omitFiles)
      ZipFixtureEntry('OEBPS/${i.href}', i.bytes, method: 0),
]);

Future<_Run> _run(
  Uint8List epub, {
  bool Function()? isCancelled,
  int? maxImages,
  int? maxTotalBytes,
}) async {
  final root = Directory.systemTemp.createTempSync('golpo_images');
  addTearDown(() => root.deleteSync(recursive: true));
  final work = Directory('${root.path}/work')..createSync();
  File('${work.path}/book.epub').writeAsBytesSync(epub);
  final fs = ReadRecordingFileSystem(const IoImportFileSystem());
  final staged =
      await EpubArchiveGuard(
        fileSystem: fs,
        inflater: createIoZipInflater,
      ).extract(
        archivePath: '${work.path}/book.epub',
        stagingDirectory: '${work.path}/staging',
      );
  staged as EpubArchiveStaged;
  final read = await readEpubPackage(fileSystem: fs, staged: staged);
  final package = (read as EpubPackageRead).package;
  final content = await convertEpubContent(
    fileSystem: fs,
    staged: staged,
    package: package,
  ) as EpubContentConverted;
  fs.reads.clear();
  final cache = '${root.path}/cache';
  Directory(cache).createSync();
  final extraction = await extractEpubImages(
    fileSystem: fs,
    staged: staged,
    images: content.images,
    cacheDirectory: cache,
    isCancelled: isCancelled,
    maxImages: maxImages ?? CompanionTextLimits.maxImagesPerText,
    maxTotalBytes: maxTotalBytes ?? CompanionTextLimits.maxImageTotalBytes,
  );
  final files = <String, Uint8List>{};
  final img = Directory('$cache/img');
  if (img.existsSync()) {
    for (final f in img.listSync()) {
      files[f.uri.pathSegments.last] = (f as File).readAsBytesSync();
    }
  }
  final outside = [
    for (final e in root.listSync())
      if (e.path != cache && e.path != work.path) e.path,
  ];
  return _Run(
    applyEpubImages(content.chapters, extraction),
    extraction,
    files,
    List.of(fs.reads),
    outside,
  );
}

bool _contains(Uint8List bytes, String needle) =>
    latin1.decode(bytes, allowInvalid: true).contains(needle);

img.Image _decode(Uint8List b) => img.decodeImage(b)!;

void main() {
  group('formats', () {
    test('PNG, JPEG, GIF and WebP are stored, with their sizes', () async {
      final r = await _run(
        _epub([
          _Img('p', 'p.png', 'image/png', _png(40, 20), alt: 'A png'),
          _Img('j', 'j.jpg', 'image/jpeg', _jpegWithExif(30, 30)),
          _Img(
            'g',
            'g.gif',
            'image/gif',
            img.encodeGif(img.Image(width: 8, height: 6)),
          ),
          _Img('w', 'w.webp', 'image/webp', _webp),
        ]),
      );
      expect(r.extraction.refused, isEmpty, reason: '${r.extraction.refused}');
      expect(r.files.keys.toSet(), {'p.png', 'j.jpg', 'g.png', 'w.png'});
      expect(_decode(r.files['p.png']!).width, 40);
      expect(_decode(r.files['j.jpg']!).height, 30);
      expect(_decode(r.files['g.png']!).width, 8);
      final images = r.blocks.whereType<TextImageBlock>().toList();
      expect(images.map((b) => (b.path, b.width, b.height)), [
        ('img/p.png', 40, 20),
        ('img/j.jpg', 30, 30),
        ('img/g.png', 8, 6),
        ('img/w.png', 1, 1),
      ]);
      expect(images.first.altText, 'A png');
    });

    test('a large image is scaled to the maximum edge, aspect kept', () async {
      final r = await _run(
        _epub([_Img('a', 'a.png', 'image/png', _png(3200, 1600))]),
      );
      final b = r.blocks.whereType<TextImageBlock>().single;
      expect((b.width, b.height), (1600, 800));
      expect(_decode(r.files['a.png']!).width, 1600);
    });

    test('a small image is not enlarged', () async {
      final r = await _run(
        _epub([_Img('a', 'a.png', 'image/png', _png(10, 10))]),
      );
      expect(r.blocks.whereType<TextImageBlock>().single.width, 10);
    });

    test('an animated GIF keeps its first frame', () async {
      final r = await _run(
        _epub([_Img('a', 'a.gif', 'image/gif', _animatedGif())]),
      );
      final stored = _decode(r.files['a.png']!);
      expect(stored.numFrames, 1);
      final px = stored.getPixel(2, 2);
      expect((px.r, px.b), (255, 0));
    });
  });

  group('refusals never fail the chapter', () {
    test('oversized declared size (over 40 megapixels)', () async {
      final r = await _run(
        _epub([
          _Img('a', 'a.png', 'image/png', _lyingPng(7000, 7000), alt: 'Big'),
          _Img('b', 'b.png', 'image/png', _lyingPng(20000, 20000)),
        ]),
      );
      expect(r.files, isEmpty);
      expect(r.extraction.refused.keys, {'img/a.png', 'img/b.png'});
      expect(r.extraction.refused['img/a.png'], contains('megapixels'));
      expect(r.extraction.warnings, hasLength(2));
      // The chapter keeps its text; the refused image shows its alt text.
      expect(r.blocks.whereType<TextImageBlock>(), isEmpty);
      expect(r.blocks.map((b) => b.plainText), ['Text.', 'Big']);
    });

    test('exactly under the limit still decodes size-wise', () {
      final o = processEpubImage(_lyingPng(40000, 1), 'image/png');
      expect(o, isA<EpubImageProcessedRefused>());
      expect((o as EpubImageProcessedRefused).reason, contains('absurd'));
    });

    test('decompression bombs: tiny files declaring huge sizes', () async {
      final r = await _run(
        _epub([
          _Img('a', 'a.png', 'image/png', _lyingPng(30000, 30000)),
          _Img('b', 'b.gif', 'image/gif', _lyingGif(9000, 9000)),
        ]),
      );
      expect(r.files, isEmpty);
      expect(r.extraction.refused, hasLength(2));
      expect(r.blocks.map((b) => b.plainText), ['Text.']);
    });

    test('the bound is checked before decoding', () {
      final sw = Stopwatch()..start();
      processEpubImage(_lyingPng(30000, 30000), 'image/png');
      expect(sw.elapsedMilliseconds, lessThan(budgetOf(500)));
    });

    test('declared type differs from the real format', () async {
      final r = await _run(
        _epub([
          _Img('a', 'a.jpg', 'image/jpeg', _png(4, 4)),
          _Img('b', 'b.png', 'image/png', utf8.encode('not an image at all')),
          _Img('c', 'c.png', 'image/png', const <int>[]),
        ]),
      );
      expect(r.files, isEmpty);
      expect(r.extraction.refused['img/a.jpg'], contains('png'));
      expect(r.extraction.refused, hasLength(3));
    });

    test('a truncated image', () async {
      final png = _png(64, 64, noise: true);
      final r = await _run(
        _epub([
          _Img('a', 'a.png', 'image/png', png.sublist(0, png.length ~/ 2)),
        ]),
      );
      expect(r.files, isEmpty);
      expect(r.extraction.refused, hasLength(1));
    });

    test('an image file over the byte limit is refused unread', () {
      final big = Uint8List(CompanionTextLimits.maxImageFileBytes + 1)
        ..setRange(0, 4, _pngHead);
      expect(
        processEpubImage(big, 'image/png'),
        isA<EpubImageProcessedRefused>(),
      );
    });

    test('a manifest item missing from the archive', () async {
      final without = _epub([
        _Img('a', 'gone.png', 'image/png', _png(4, 4)),
      ], omitFiles: true);
      final r = await _run(without);
      expect(r.files, isEmpty);
      expect(r.extraction.stored, isEmpty);
      expect(r.blocks.map((b) => b.plainText), ['Text.']);
    });

    test('a path traversal href reads and writes nothing outside', () async {
      final r = await _run(
        _epub([
          _Img('a', '../../outside.png', 'image/png', _png(4, 4), alt: 'Out'),
        ]),
      );
      expect(r.files, isEmpty);
      expect(r.outside, isEmpty);
      expect(r.blocks.whereType<TextImageBlock>(), isEmpty);
      expect(r.chapters.single.blocks.first.plainText, 'Text.');
    });
  });

  group('metadata is stripped', () {
    test('EXIF and PNG text chunks do not survive', () async {
      final source = _jpegWithExif(30, 30);
      expect(_contains(source, 'SecretCamera'), isTrue);
      final png = _pngWithText(10, 10);
      expect(_contains(png, 'SECRETNOTE'), isTrue);
      final r = await _run(
        _epub([
          _Img('j', 'j.jpg', 'image/jpeg', source),
          _Img('p', 'p.png', 'image/png', png),
        ]),
      );
      expect(r.files, hasLength(2));
      for (final bytes in r.files.values) {
        expect(_contains(bytes, 'SecretCamera'), isFalse);
        expect(_contains(bytes, 'SECRETNOTE'), isFalse);
        expect(_contains(bytes, 'Exif'), isFalse);
        expect(_contains(bytes, 'tEXt'), isFalse);
      }
    });
  });

  group('alternative text', () {
    test('survives as bounded plain text', () async {
      final long = 'x' * 5000;
      final r = await _run(
        _epub([
          _Img('a', 'a.png', 'image/png', _png(4, 4), alt: '<b>Bold</b> & "q"'),
          _Img('b', 'b.png', 'image/png', _png(5, 5), alt: long),
        ]),
      );
      final images = r.blocks.whereType<TextImageBlock>().toList();
      expect(images[0].altText, '<b>Bold</b> & "q"');
      expect(images[1].altText.length, lessThanOrEqualTo(1000));
      expect(images[1].altText.length, greaterThan(100));
    });
  });

  group('remote and foreign images', () {
    test('a remote image is never read, fetched or written', () async {
      final r = await _run(
        _epub(
          const [],
          extraBody:
              '<p><img src="https://tracker.example/pixel.gif" alt="t"/>'
              '<img src="data:image/png;base64,AAAA" alt="d"/>'
              '<img src="//cdn.example/x.png"/></p>',
        ),
      );
      expect(r.files, isEmpty);
      expect(r.reads, isEmpty);
      expect(r.extraction.stored, isEmpty);
      expect(r.blocks.whereType<TextImageBlock>(), isEmpty);
    });

    test('the scripted fixture EPUB yields no image at all', () async {
      final r = await _run(scriptedEpub());
      expect(r.extraction.stored, isEmpty);
      expect(r.files, isEmpty);
      expect(r.blocks.whereType<TextImageBlock>(), isEmpty);
      expect(r.reads, isEmpty);
    });
  });

  group('output', () {
    test('is deterministic', () async {
      final epub = _epub([
        _Img('a', 'a.png', 'image/png', _png(2000, 900, noise: true)),
        _Img('j', 'j.jpg', 'image/jpeg', _jpegWithExif(64, 64)),
      ]);
      final a = await _run(epub);
      final b = await _run(epub);
      expect(a.files.keys, b.files.keys);
      for (final k in a.files.keys) {
        expect(a.files[k], b.files[k], reason: k);
      }
    });

    test('the sample EPUB illustration is stored', () async {
      final r = await _run(sampleEpub3());
      expect(r.extraction.refused, isEmpty);
      expect(r.files.keys, ['img.png']);
    });
  });

  group('cancellation and limits', () {
    test('cancellation stops between images', () async {
      var calls = 0;
      final r = await _run(
        _epub([
          _Img('a', 'a.png', 'image/png', _png(4, 4)),
          _Img('b', 'b.png', 'image/png', _png(5, 5)),
          _Img('c', 'c.png', 'image/png', _png(6, 6)),
        ]),
        isCancelled: () => ++calls > 1,
      );
      expect(r.extraction.cancelled, isTrue);
      expect(r.extraction.stored.keys, ['img/a.png']);
    });

    test('too many images: the rest are omitted with a warning', () async {
      final r = await _run(
        _epub([
          for (var i = 0; i < 5; i++)
            _Img('i$i', 'i$i.png', 'image/png', _png(4 + i, 4)),
        ]),
        maxImages: 3,
      );
      expect(r.extraction.stored, hasLength(3));
      expect(r.extraction.refused.values, everyElement('too many images'));
      expect(r.blocks.whereType<TextImageBlock>(), hasLength(3));
    });

    test('total stored bytes are capped', () async {
      final one = _png(30, 30, noise: true).length;
      final r = await _run(
        _epub([
          _Img('a', 'a.png', 'image/png', _png(30, 30, noise: true)),
          _Img('b', 'b.png', 'image/png', _png(30, 30, noise: true)),
        ]),
        maxTotalBytes: one + 10,
      );
      expect(r.extraction.stored.keys, ['img/a.png']);
      expect(r.extraction.refused['img/b.png'], contains('total'));
    });

    test('no partial file is left behind', () async {
      final r = await _run(
        _epub([_Img('a', 'a.png', 'image/png', _png(4, 4))]),
      );
      expect(r.files.keys.every((k) => !k.endsWith('.part')), isTrue);
    });
  });
}
