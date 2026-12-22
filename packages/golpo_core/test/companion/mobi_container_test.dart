// The MOBI container reader (add-companion-texts task 2.7, design D5):
// PalmDB and MOBI headers, PalmDOC and HUFF/CDIC decompression with
// trailing entries, EXTH metadata, image records, KF8 parts, bounded reads
// and typed refusals. Files are generated in code (test/support/
// mobi_fixtures.dart) plus the text-reader sample MOBI.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/mobi_fixtures.dart';
import '../support/text_reader_fixtures.dart';

Future<MobiContainer> _open(Uint8List bytes) async {
  final r = await MobiContainer.openBytes(bytes);
  expect(r, isA<MobiOk<MobiContainer>>(), reason: '$r');
  return (r as MobiOk<MobiContainer>).value;
}

Future<MobiFailure<MobiContainer>> _refused(Uint8List bytes) async {
  final r = await MobiContainer.openBytes(bytes);
  expect(r, isA<MobiFailure<MobiContainer>>(), reason: '$r');
  return r as MobiFailure<MobiContainer>;
}

Future<Uint8List> _text(MobiPart part) async {
  final r = await part.readText();
  expect(r, isA<MobiOk<MobiText>>(), reason: '$r');
  return (r as MobiOk<MobiText>).value.bytes;
}

Future<MobiFailure<MobiText>> _textRefused(MobiPart part) async {
  final r = await part.readText();
  expect(r, isA<MobiFailure<MobiText>>(), reason: '$r');
  return r as MobiFailure<MobiText>;
}

/// A record-0 field offset written into a generated file.
Uint8List _withRecord0(
  Uint8List file,
  void Function(ByteData d, int r0) edit,
) => patched(file, (d) => edit(d, recordOffset(file, 0)));

void main() {
  final html = generatedHtml();

  group('reads every compression', () {
    for (final (name, code) in [
      ('no compression', MobiCodes.none),
      ('PalmDOC', MobiCodes.palmDoc),
      ('HUFF/CDIC', MobiCodes.huffCdic),
    ]) {
      for (final encoding in [65001, 1252]) {
        for (final flags in [0, 1, 0x3, 0x7, 0x8005]) {
          test('$name, encoding $encoding, extra flags $flags', () async {
            final file = buildMobi(
              compression: code,
              encoding: encoding,
              extraFlags: flags,
            );
            final c = await _open(file);
            final part = c.primary;
            expect(c.mobi6, same(part));
            expect(c.kf8, isNull);
            expect(part.header.compression?.code, code);
            expect(part.encoding.codePage, encoding);
            expect(part.header.extraDataFlags, flags);
            expect(part.textRecordCount, greaterThanOrEqualTo(3));
            expect(await _text(part), encodeMobiText(html, encoding));
            expect(c.warnings, isEmpty);
            await c.close();
          });
        }
      }
    }

    test('text records are readable one by one and in order', () async {
      final c = await _open(buildMobi(compression: MobiCodes.huffCdic));
      final whole = await c.primary.readText();
      final text = (whole as MobiOk<MobiText>).value;
      expect(text.recordStarts.first, 0);
      for (var i = 0; i < c.primary.textRecordCount; i++) {
        final r = await c.primary.readTextRecord(i);
        final bytes = (r as MobiOk<Uint8List>).value;
        expect(
          bytes,
          text.bytes.sublist(
            text.recordStarts[i],
            i + 1 < text.recordStarts.length
                ? text.recordStarts[i + 1]
                : text.bytes.length,
          ),
        );
      }
      expect(
        await c.primary.readTextRecord(c.primary.textRecordCount),
        isA<MobiFailure<Uint8List>>(),
      );
      await c.close();
    });
  });

  group('headers and metadata', () {
    test('EXTH title, authors, language and the record indexes', () async {
      final file = buildMobi(
        title: 'The Harbour',
        authors: ['Ann Writer', 'Bo Second'],
        language: 'en-GB',
        images: [pngBytes, jpegBytes, gifBytes],
        cover: 1,
        indx: true,
        extraExth: [(101, 'Golpo Press'.codeUnits)],
      );
      final c = await _open(file);
      final m = c.metadata;
      expect(m.title, 'The Harbour');
      expect(m.authors, ['Ann Writer', 'Bo Second']);
      expect(m.language, 'en-GB');
      expect(m.publisher, 'Golpo Press');
      expect(m.coverImage, 1);
      expect(m.kf8Boundary, isNull);
      final p = c.primary;
      final n = p.textRecordCount;
      expect(p.header.version, 6);
      expect(p.header.mobiType, 2);
      expect(p.firstNonBookRecord, n + 1);
      expect(p.firstContentRecord, 1);
      expect(p.lastContentRecord, n);
      expect(p.firstImageRecord, n + 1);
      expect(p.ncxRecord, n + 4);
      expect(p.flisRecord, n + 5);
      expect(p.fcisRecord, n + 6);
      expect(c.eofRecord, c.database.recordCount - 1);
      final indx = await c.readRecord(p.ncxRecord!);
      expect(
        String.fromCharCodes((indx as MobiOk<Uint8List>).value, 0, 4),
        'INDX',
      );
      await c.close();
    });

    test('a MOBI header longer than known is read by its length', () async {
      final c = await _open(buildMobi(mobiHeaderLength: 400));
      expect(c.primary.header.mobiHeaderLength, 400);
      expect(c.metadata.title, 'Generated Book');
      expect(await _text(c.primary), encodeMobiText(html, 65001));
      await c.close();
    });

    test('a short MOBI header has no extra-data flags or INDX', () async {
      final c = await _open(
        buildMobi(mobiHeaderLength: 0xE4 - 4, extraFlags: 0),
      );
      expect(c.primary.header.extraDataFlags, 0);
      expect(c.primary.ncxRecord, isNull);
      expect(await _text(c.primary), encodeMobiText(html, 65001));
      await c.close();
    });

    test('the full name is the title without EXTH 503', () async {
      final file = buildMobi(title: 'Full Name Title');
      // Turn the EXTH off: flag bit 0x40 at record 0 + 128.
      final c = await _open(
        _withRecord0(file, (d, r0) => d.setUint32(r0 + 128, 0)),
      );
      expect(c.metadata.title, 'Full Name Title');
      expect(c.metadata.authors, isEmpty);
      // The locale (9, English) gives the language.
      expect(c.metadata.language, 'en');
      await c.close();
    });

    test('a damaged EXTH block keeps the records before the damage', () async {
      final file = buildMobi(authors: ['First', 'Second']);
      final r0 = recordOffset(file, 0);
      final exth = r0 + 16 + 232;
      // The second record's length runs past the block.
      final firstLength = ByteData.sublistView(file).getUint32(exth + 16);
      final c = await _open(
        patched(file, (d) => d.setUint32(exth + 12 + firstLength + 4, 99999)),
      );
      expect(c.metadata.authors, ['First']);
      await c.close();
    });

    test('a bare PalmDOC (TEXtREAd) book', () async {
      const text = 'Plain PalmDOC text. Plain PalmDOC text, repeated. café';
      final c = await _open(palmDocBook(text));
      expect(c.database.identifier, 'TEXtREAd');
      expect(c.primary.header.hasMobiHeader, isFalse);
      expect(c.primary.encoding, MobiTextEncoding.windows1252);
      expect(c.metadata.title, 'PalmDOC Book');
      final bytes = await _text(c.primary);
      expect(c.primary.encoding.decode(bytes), text);
      await c.close();
    });

    test('the sample MOBI of the text-reader fixtures', () async {
      final c = await _open(sampleMobi());
      expect(c.metadata.title, 'Tiny Novel');
      final bytes = await _text(c.primary);
      expect(
        c.primary.encoding.decode(bytes),
        contains('<h1>Chapter Two</h1>'),
      );
      expect(c.primary.ncxRecord, isNull);
      await c.close();
    });
  });

  group('images', () {
    test('image records by number, sniffed by magic number', () async {
      final c = await _open(
        buildMobi(images: [pngBytes, jpegBytes, gifBytes, Uint8List(8)]),
      );
      final types = <MobiImageType?>[];
      for (var n = 0; n < 6; n++) {
        final r = await c.readImage(n);
        types.add((r as MobiOk<MobiImage?>).value?.type);
      }
      // 3 is not an image; 4 and 5 are FLIS and FCIS.
      expect(types, [
        MobiImageType.png,
        MobiImageType.jpeg,
        MobiImageType.gif,
        null,
        null,
        null,
      ]);
      final first = (await c.readImage(0)) as MobiOk<MobiImage?>;
      expect(first.value!.bytes, pngBytes);
      expect(first.value!.type.mediaType, 'image/png');
      expect(((await c.readImage(-1)) as MobiOk<MobiImage?>).value, isNull);
      expect(
        ((await c.readImage(1 << 40)) as MobiOk<MobiImage?>).value,
        isNull,
      );
      await c.close();
    });

    test('a book without images has none', () async {
      final c = await _open(buildMobi());
      expect(c.primary.firstImageRecord, isNull);
      expect(((await c.readImage(0)) as MobiOk<MobiImage?>).value, isNull);
      await c.close();
    });
  });

  group('KF8', () {
    test('a combined file reads both parts (EXTH 121)', () async {
      const kf8 = '<html><body><p>KF8 part text</p></body></html>';
      for (final code in [MobiCodes.palmDoc, MobiCodes.huffCdic]) {
        final c = await _open(
          buildMobi(compression: code, kf8Html: kf8, images: [pngBytes]),
        );
        expect(c.mobi6, isNotNull);
        expect(c.kf8, isNotNull);
        expect(c.primary, same(c.mobi6));
        expect(c.kf8!.isKf8, isTrue);
        expect(c.metadata.kf8Boundary, c.kf8!.recordBase);
        expect(await _text(c.mobi6!), encodeMobiText(html, 65001));
        expect(await _text(c.kf8!), encodeMobiText(kf8, 65001));
        expect(c.kf8!.fdstRecord, isNotNull);
        expect(c.mobi6!.recordEnd, c.kf8!.recordBase - 1);
        final image = (await c.readImage(0)) as MobiOk<MobiImage?>;
        expect(image.value?.type, MobiImageType.png);
        expect(c.warnings, isEmpty);
        await c.close();
      }
    });

    test('a KF8-only file has only the KF8 part', () async {
      final c = await _open(buildMobi(kf8Only: true));
      expect(c.mobi6, isNull);
      expect(c.primary, same(c.kf8));
      expect(c.kf8!.header.version, 8);
      expect(c.kf8!.fdstRecord, isNotNull);
      expect(await _text(c.primary), encodeMobiText(html, 65001));
      await c.close();
    });

    test('a broken KF8 part is ignored and the MOBI 6 part read', () async {
      final file = buildMobi(kf8Html: '<p>k</p>');
      final c0 = await _open(file);
      final base = c0.kf8!.recordBase;
      await c0.close();
      final broken = patched(
        file,
        (d) => d.setUint16(recordOffset(file, base), 77), // compression
      );
      final c = await _open(broken);
      expect(c.kf8, isNull);
      expect(c.warnings.single, contains('KF8 part ignored'));
      expect(await _text(c.primary), encodeMobiText(html, 65001));
      await c.close();
    });

    test('an encrypted KF8 part is DRM', () async {
      final file = buildMobi(kf8Html: '<p>k</p>');
      final c0 = await _open(file);
      final base = c0.kf8!.recordBase;
      await c0.close();
      final r = await _refused(
        patched(file, (d) => d.setUint16(recordOffset(file, base) + 12, 2)),
      );
      expect(r.problem, MobiProblem.encrypted);
      expect(r.reason, TextRefusal.drmProtected);
    });

    test('a boundary outside the file is ignored with a warning', () async {
      final c = await _open(
        buildMobi(
          extraExth: [
            (121, const [0, 0, 0xFF, 0xFF]),
          ],
        ),
      );
      expect(c.kf8, isNull);
      expect(c.warnings.single, contains('KF8 boundary'));
      await c.close();
    });
  });

  group('refusals', () {
    test('an unsupported compression is refused as unsupported', () async {
      for (final bytes in [
        buildMobi(compression: 99),
        sampleMobi(compression: unsupportedMobiCompression),
      ]) {
        final r = await _refused(bytes);
        expect(r.problem, MobiProblem.unsupportedCompression);
        expect(r.reason, TextRefusal.mobiUnsupported);
        expect(r.reason.message, 'This MOBI file uses an unsupported format');
      }
    });

    test('an unsupported text encoding is refused as unsupported', () async {
      final r = await _refused(buildMobi(encoding: 1200));
      expect(r.problem, MobiProblem.unsupportedEncoding);
      expect(r.reason, TextRefusal.mobiUnsupported);
    });

    test('encryption is DRM', () async {
      final r = await _refused(buildMobi(encryption: 2));
      expect(r.problem, MobiProblem.encrypted);
    });

    test('a file that is not a PalmDB book', () async {
      final file = patched(buildMobi(), (d) => d.setUint32(60, 0x41424344));
      expect((await _refused(file)).problem, MobiProblem.notMobi);
      expect((await _refused(Uint8List(40))).problem, MobiProblem.truncated);
    });

    test('records out of order, overlapping or outside the file', () async {
      final file = buildMobi();
      final cases = {
        'descending': patched(
          file,
          (d) => d.setUint32(78 + 8 * 3, recordOffset(file, 1) - 1),
        ),
        'before the table': patched(file, (d) => d.setUint32(78, 10)),
        'past the end': patched(
          file,
          (d) => d.setUint32(78 + 8 * 2, file.length + 1),
        ),
        'record count past the table': patched(
          file,
          (d) => d.setUint16(76, 0xFFFF),
        ),
        'no records': patched(file, (d) => d.setUint16(76, 0)),
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        final r = await _refused(value);
        expect(r.problem, MobiProblem.truncated, reason: key);
      }
    });

    test('more text records than records', () async {
      final r = await _refused(
        _withRecord0(buildMobi(), (d, r0) => d.setUint16(r0 + 8, 5000)),
      );
      expect(r.problem, MobiProblem.truncated);
    });

    test('a record size over the ceiling', () async {
      final r = await _refused(
        _withRecord0(buildMobi(), (d, r0) => d.setUint16(r0 + 10, 0xFFFF)),
      );
      expect(r.problem, MobiProblem.overLimit);
    });

    test('a declared text length over the limit', () async {
      final r = await _refused(
        _withRecord0(buildMobi(), (d, r0) => d.setUint32(r0 + 4, 0xFFFFFFFF)),
      );
      expect(r.problem, MobiProblem.overLimit);
    });

    test('a record that decompresses past the record size', () async {
      for (final code in [MobiCodes.none, MobiCodes.palmDoc]) {
        final c = await _open(
          _withRecord0(
            buildMobi(compression: code),
            (d, r0) => d.setUint16(r0 + 10, 1000),
          ),
        );
        expect((await _textRefused(c.primary)).problem, MobiProblem.overLimit);
        await c.close();
      }
    });

    test('a back-reference before the start of the record', () async {
      // Record 1 begins with a back-reference of distance 1 at offset 0.
      final file = buildMobi(compression: MobiCodes.palmDoc);
      final c = await _open(
        patched(file, (d) => d.setUint16(recordOffset(file, 1), 0x8008)),
      );
      final r = await c.primary.readTextRecord(0);
      expect((r as MobiFailure<Uint8List>).problem, MobiProblem.corrupt);
      expect(r.detail, contains('before the start'));
      await c.close();
    });

    test('trailing entries longer than the record', () async {
      final file = buildMobi(extraFlags: 2);
      final end = recordOffset(file, 2) - 1; // last byte of record 1
      // A four-byte size with no end marker: 2^28 - 1 bytes.
      final c = await _open(
        patched(file, (d) => d.setUint32(end - 3, 0x7F7F7F7F)),
      );
      final r = await c.primary.readTextRecord(0);
      expect((r as MobiFailure<Uint8List>).problem, MobiProblem.corrupt);
      await c.close();
    });

    test('HUFF/CDIC without its HUFF record', () async {
      final c = await _open(
        _withRecord0(
          buildMobi(compression: MobiCodes.huffCdic),
          (d, r0) => d.setUint32(r0 + 112, 0xFFFFFFFF),
        ),
      );
      expect((await _textRefused(c.primary)).problem, MobiProblem.truncated);
      await c.close();
    });

    test('too many HUFF/CDIC records', () async {
      final c = await _open(
        _withRecord0(
          buildMobi(compression: MobiCodes.huffCdic),
          (d, r0) => d.setUint32(r0 + 116, 100000),
        ),
      );
      expect((await _textRefused(c.primary)).problem, MobiProblem.overLimit);
      await c.close();
    });
  });

  group('decompression routines', () {
    test('PalmDOC round-trips random and repetitive data', () {
      final random = Random(7);
      for (var round = 0; round < 50; round++) {
        final length = random.nextInt(4096);
        final input = Uint8List.fromList([
          for (var i = 0; i < length; i++)
            round.isEven ? random.nextInt(256) : ' abcab'.codeUnitAt(i % 6),
        ]);
        expect(decompressPalmDoc(palmDocCompress(input), 4096), input);
      }
    });

    test('PalmDOC overlapping copies repeat the last bytes', () {
      // 'a', then distance 1 length 10.
      final out = decompressPalmDoc(Uint8List.fromList([0x61, 0x80, 0x0F]), 64);
      expect(String.fromCharCodes(out), 'a' * 11);
    });

    test('PalmDOC cut inside a literal run or a pair', () {
      for (final input in [
        [0x05, 0x61],
        [0x61, 0x80],
      ]) {
        expect(
          () => decompressPalmDoc(Uint8List.fromList(input), 64),
          throwsA(isA<Object>()),
        );
      }
    });

    test('trailing entry sizes', () {
      // Text, multibyte overlap of 2 (+1 count byte), one bit-1 entry of 3.
      final record = Uint8List.fromList([
        ...'text'.codeUnits,
        0xA9,
        0xB0,
        2,
        0x01,
        0x02,
        0x83,
      ]);
      expect(mobiTextLength(record, 0x3), 4);
      expect(mobiTextLength(record, 0x0), record.length);
    });

    HuffCdicDecoder decoder(HuffCdicTable t) =>
        HuffCdicDecoder(t.huffRecord(), t.cdicRecords());

    test('HUFF/CDIC literal, compressed and nested phrases', () {
      final t = HuffCdicTable(phrases: defaultHuffPhrases);
      final input = 'the chapter of the sea, the chapter'.codeUnits;
      final d = decoder(t);
      expect(d.phraseCount, 259);
      expect(d.decompress(t.encode(input), 4096), input);
      // Decoded phrases are reused.
      expect(d.decompress(t.encode(input), 4096), input);
    });

    test('a phrase that refers to itself is refused', () {
      final t = HuffCdicTable(
        phrases: const [HuffPhrase('ab', compressed: true)],
      );
      t.replaceEntry(256, HuffCdicTable.encodeSymbols([256]), literal: false);
      expect(
        () => decoder(t).decompress(HuffCdicTable.encodeSymbols([256]), 4096),
        throwsA(isA<Object>().having((e) => '$e', 'error', contains('itself'))),
      );
    });

    test('phrases nested deeper than the cap are refused', () {
      final phrases = [
        for (var k = 0; k <= CompanionTextLimits.maxMobiHuffDepth + 2; k++)
          HuffPhrase('q${'z' * k}', compressed: true),
      ];
      final t = HuffCdicTable(phrases: phrases);
      final deepest = 'q${'z' * (phrases.length - 1)}'.codeUnits;
      expect(
        () => decoder(t).decompress(t.encode(deepest), 4096),
        throwsA(isA<Object>().having((e) => '$e', 'error', contains('deep'))),
      );
      // Within the cap it decodes.
      final shallow = 'q${'z' * 10}'.codeUnits;
      expect(decoder(t).decompress(t.encode(shallow), 4096), shallow);
    });

    test('a phrase index outside the dictionary is refused', () {
      final t = HuffCdicTable();
      expect(
        () => decoder(t).decompress(HuffCdicTable.encodeSymbols([300]), 4096),
        throwsA(isA<Object>()),
      );
    });

    test('a CDIC with too many bits or a bad magic is refused', () {
      final t = HuffCdicTable();
      final cdic = t.cdicRecords().first;
      final wide = Uint8List.fromList(cdic);
      ByteData.sublistView(wide).setUint32(12, 30);
      expect(
        () => HuffCdicDecoder(t.huffRecord(), [wide]),
        throwsA(isA<Object>()),
      );
      final bad = Uint8List.fromList(t.huffRecord())..[0] = 0;
      expect(() => HuffCdicDecoder(bad, [cdic]), throwsA(isA<Object>()));
    });

    test('output past the cap is refused', () {
      final t = HuffCdicTable(phrases: defaultHuffPhrases);
      expect(
        () => decoder(t).decompress(t.encode(List.filled(200, 0x61)), 100),
        throwsA(isA<Object>()),
      );
    });
  });

  group('on the file system', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('golpo_mobi_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('opens, reads and closes a file with random access', () async {
      const fs = IoImportFileSystem();
      final path = '${tmp.path}/book.mobi';
      File(path).writeAsBytesSync(
        buildMobi(compression: MobiCodes.huffCdic, images: [jpegBytes]),
      );
      final r = await openMobiContainer(fs, path);
      final c = (r as MobiOk<MobiContainer>).value;
      // Concurrent reads do not interleave.
      final results = await Future.wait([
        c.primary.readText(),
        c.readImage(0),
        c.primary.readTextRecord(1),
      ]);
      expect(results, everyElement(isA<MobiOk<Object?>>()));
      expect(
        ((results[0] as MobiOk<MobiText>).value.bytes),
        encodeMobiText(html, 65001),
      );
      await c.close();
      final after = await c.primary.readTextRecord(0);
      expect((after as MobiFailure<Uint8List>).problem, MobiProblem.unreadable);
    });

    test('a missing file is unreadable', () async {
      final r = await openMobiContainer(
        const IoImportFileSystem(),
        '${tmp.path}/none.mobi',
      );
      expect((r as MobiFailure<MobiContainer>).problem, MobiProblem.unreadable);
    });

    test('the link-time check refuses only what cannot be decoded', () async {
      const fs = IoImportFileSystem();
      Future<MobiFailure<void>?> check(Uint8List bytes) async {
        final path = '${tmp.path}/check.mobi';
        File(path).writeAsBytesSync(bytes);
        return checkMobiSupported(fs, path);
      }

      expect(await check(buildMobi()), isNull);
      expect(await check(buildMobi(compression: MobiCodes.huffCdic)), isNull);
      expect(await check(palmDocBook('text')), isNull);
      expect(
        (await check(buildMobi(compression: 99)))?.problem,
        MobiProblem.unsupportedCompression,
      );
      expect(
        (await check(buildMobi(encoding: 936)))?.problem,
        MobiProblem.unsupportedEncoding,
      );
      expect((await check(Uint8List(50)))?.problem, MobiProblem.truncated);
    });
  });

  test('seeded mutations only ever give typed outcomes', () async {
    final bases = [
      buildMobi(
        html: generatedHtml(paragraphs: 16),
        compression: MobiCodes.huffCdic,
        extraFlags: 0x3,
        recordSize: 512,
        images: [pngBytes],
      ),
      buildMobi(
        html: generatedHtml(paragraphs: 16),
        recordSize: 512,
        extraFlags: 0x1,
        kf8Html: '<p>KF8 text of the combined file.</p>',
      ),
    ];
    final random = Random(2007);
    const extremes = [0, 1, 0x7F, 0x80, 0xFF, 0xFFFF, 0x7FFFFFFF, 0xFFFFFFFF];
    var opened = 0;
    for (var i = 0; i < 2400; i++) {
      final base = bases[i % bases.length];
      final bytes = Uint8List.fromList(base);
      final d = ByteData.sublistView(bytes);
      switch (random.nextInt(3)) {
        case 0:
          for (var k = 1 + random.nextInt(8); k > 0; k--) {
            bytes[random.nextInt(bytes.length)] = random.nextInt(256);
          }
        case 1:
          // A header or record-table field.
          final at = random.nextInt(min(bytes.length - 4, 900));
          d.setUint32(at, extremes[random.nextInt(extremes.length)]);
        default:
          final at = random.nextInt(bytes.length - 2);
          d.setUint16(at, extremes[random.nextInt(6)]);
      }
      final file = random.nextInt(8) == 0
          ? Uint8List.sublistView(bytes, 0, random.nextInt(bytes.length))
          : bytes;
      final outcomes = <MobiResult<Object?>>[];
      final r = await MobiContainer.openBytes(file);
      outcomes.add(r);
      if (r case MobiOk(value: final c)) {
        opened++;
        for (final part in [?c.mobi6, ?c.kf8]) {
          outcomes
            ..add(await part.readText())
            ..add(await part.readTextRecord(random.nextInt(4)));
        }
        outcomes
          ..add(await c.readImage(random.nextInt(3)))
          ..add(await c.readRecord(random.nextInt(c.database.recordCount + 2)));
        await c.close();
      }
      for (final o in outcomes) {
        if (o case MobiFailure(:final detail, :final problem)) {
          expect(
            detail,
            isNot(startsWith('unexpected')),
            reason: 'iteration $i: ${problem.name} $detail',
          );
        }
      }
    }
    expect(opened, greaterThan(100));
  });
}
