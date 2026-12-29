import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/import_test_file_systems.dart';
import '../support/zip_fixtures.dart';

final _fixtures =
    '${findRepoRoot().path}/packages/golpo_core/test/fixtures/companion';

Uint8List _fixture(String name) => File('$_fixtures/$name').readAsBytesSync();

/// A well-formed EPUB container.
Uint8List _epub({
  String mimetype = 'application/epub+zip',
  int method = 0,
  bool mimetypeFirst = true,
}) {
  final entries = [
    ZipFixtureEntry('mimetype', mimetype.codeUnits, method: method),
    ZipFixtureEntry('META-INF/container.xml', '<container/>'.codeUnits),
    ZipFixtureEntry('OEBPS/ch1.xhtml', '<html/>'.codeUnits),
  ];
  return buildZip(mimetypeFirst ? entries : entries.reversed.toList());
}

Uint8List _mobi({int length = 200}) {
  final b = Uint8List(length)..setRange(0, 4, 'Test'.codeUnits);
  if (length >= 68) b.setRange(60, 68, 'BOOKMOBI'.codeUnits);
  return b;
}

Future<TextSniffResult> _sniff(List<int> bytes, [String name = 'f.bin']) {
  final fs = MemoryImportFileSystem()..addFile('/in/$name', bytes);
  return sniffTextFormat(fs, '/in/$name');
}

void _expectFormat(TextSniffResult r, TextFormat f) {
  expect(r, isA<TextSniffed>());
  expect((r as TextSniffed).format, f);
}

void _expectRefused(TextSniffResult r, TextRefusal reason) {
  expect(r, isA<TextSniffRefused>());
  expect((r as TextSniffRefused).reason, reason);
}

void main() {
  test('limits carry the numbers of the design', () {
    expect(CompanionTextLimits.maxFileBytes, 100 * 1024 * 1024);
    expect(CompanionTextLimits.maxArchiveEntries, 10000);
    expect(CompanionTextLimits.maxArchiveEntryBytes, 50 * 1024 * 1024);
    expect(CompanionTextLimits.maxArchiveExpansionBytes, 400 * 1024 * 1024);
    expect(CompanionTextLimits.maxCompressionRatio, 200);
    expect(CompanionTextLimits.maxImageMegapixels, 40);
    expect(CompanionTextLimits.parseTimeout, const Duration(seconds: 60));
    expect(CompanionTextLimits.maxReplacementPercent, 1);
    expect(CompanionTextLimits.zipLimits.maxEntries, 10000);
  });

  group('EPUB', () {
    test('the sample fixture', () async {
      _expectFormat(
        await _sniff(_fixture('sample-book.epub')),
        TextFormat.epub,
      );
    });

    test('renamed to .txt is still EPUB', () async {
      _expectFormat(
        await _sniff(_fixture('sample-book.epub'), 'book.txt'),
        TextFormat.epub,
      );
    });

    test('a mimetype entry that is not first is accepted', () async {
      _expectFormat(await _sniff(_epub(mimetypeFirst: false)), TextFormat.epub);
    });

    test('a mimetype with a trailing newline is accepted', () async {
      _expectFormat(
        await _sniff(_epub(mimetype: 'application/epub+zip\n')),
        TextFormat.epub,
      );
    });

    test('a deflated mimetype is accepted with a container.xml', () async {
      _expectFormat(await _sniff(_epub(method: 8)), TextFormat.epub);
    });

    test('a plain zip is not an EPUB', () async {
      final zip = buildZip([ZipFixtureEntry('a.txt', 'hello'.codeUnits)]);
      _expectRefused(await _sniff(zip), TextRefusal.unknown);
    });

    test('a zip with another mimetype is not an EPUB', () async {
      _expectRefused(
        await _sniff(
          _epub(mimetype: 'application/vnd.oasis.opendocument.text'),
        ),
        TextRefusal.unknown,
      );
    });

    test('an empty zip is not an EPUB', () async {
      _expectRefused(await _sniff(buildZip([])), TextRefusal.unknown);
    });

    test('truncated at several points is corrupt, never unknown', () async {
      final whole = _fixture('sample-book.epub');
      for (final cut in [4, 30, 100, whole.length ~/ 2, whole.length - 30]) {
        _expectRefused(
          await _sniff(whole.sublist(0, cut), 'cut.epub'),
          TextRefusal.corrupt,
        );
      }
      _expectRefused(
        await _sniff(whole.sublist(0, whole.length - 1)),
        TextRefusal.corrupt,
      );
    });

    test('zip bomb headers are refused by the archive limits', () async {
      final tooMany = buildZip([
        for (var i = 0; i < 10001; i++) ZipFixtureEntry.folder('d$i/'),
      ]);
      _expectRefused(await _sniff(tooMany), TextRefusal.archiveLimits);

      final bigEntry = buildZip([
        ZipFixtureEntry(
          'mimetype',
          'application/epub+zip'.codeUnits,
          method: 0,
        ),
        ZipFixtureEntry(
          'big.bin',
          List.filled(100, 0),
          declaredSize: 300 * 1024 * 1024,
        ),
      ]);
      _expectRefused(await _sniff(bigEntry), TextRefusal.archiveLimits);

      // Nine entries of 49 MB: each is within 50 MB, the sum is over 400 MB.
      final total = buildZip([
        ZipFixtureEntry(
          'mimetype',
          'application/epub+zip'.codeUnits,
          method: 0,
        ),
        for (var i = 0; i < 9; i++)
          ZipFixtureEntry(
            'p$i',
            const [1],
            method: 0,
            declaredSize: 49 * 1024 * 1024,
            declaredCompressedSize: 49 * 1024 * 1024,
          ),
      ]);
      _expectRefused(await _sniff(total), TextRefusal.archiveLimits);
    });

    test('reads only a prefix and the zip directory', () async {
      final bytes = _fixture('sample-book.epub');
      final fs = MemoryImportFileSystem()..addFile('/in/b.epub', bytes);
      await sniffTextFormat(fs, '/in/b.epub');
      expect(fs.bytesRead['/in/b.epub'], lessThanOrEqualTo(bytes.length * 3));
    });
  });

  group('MOBI', () {
    test('BOOKMOBI at offset 60', () async {
      _expectFormat(await _sniff(_mobi()), TextFormat.mobi);
    });

    test('renamed to .epub is still MOBI', () async {
      _expectFormat(await _sniff(_mobi(), 'book.epub'), TextFormat.mobi);
    });

    test('the PalmDOC type is accepted', () async {
      final b = _mobi()..setRange(60, 68, 'TEXtREAd'.codeUnits);
      _expectFormat(await _sniff(b), TextFormat.mobi);
    });

    test('a header cut before 78 bytes is corrupt', () async {
      _expectRefused(await _sniff(_mobi(length: 70)), TextRefusal.corrupt);
    });

    test('a header cut before the signature is unknown', () async {
      _expectRefused(await _sniff(_mobi().sublist(0, 40)), TextRefusal.unknown);
    });
  });

  group('TXT', () {
    test('plain ASCII', () async {
      _expectFormat(await _sniff('Hello there.\n'.codeUnits), TextFormat.txt);
    });

    test('UTF-8 with a BOM', () async {
      _expectFormat(await _sniff(_fixture('utf8-bom.txt')), TextFormat.txt);
    });

    test('UTF-8 without a BOM', () async {
      _expectFormat(
        await _sniff(utf8.encode('A café near the station.\n')),
        TextFormat.txt,
      );
    });

    test('UTF-8 cut inside a character at the end of the prefix', () async {
      final long = Uint8List.fromList([
        for (var i = 0; i < 20000; i++) ...[0xC3, 0xA9],
      ]);
      _expectFormat(await _sniff(long), TextFormat.txt);
    });

    test('UTF-16 with a BOM, both byte orders', () async {
      final le = [
        0xFF,
        0xFE,
        for (final c in 'Hello\n'.codeUnits) ...[c, 0],
      ];
      final be = [
        0xFE,
        0xFF,
        for (final c in 'Hello\n'.codeUnits) ...[0, c],
      ];
      _expectFormat(await _sniff(le), TextFormat.txt);
      _expectFormat(await _sniff(be), TextFormat.txt);
    });

    test('UTF-16 without a BOM for Latin text', () async {
      final le = [
        for (final c in 'Hello there, reader.'.codeUnits) ...[c, 0],
      ];
      final be = [
        for (final c in 'Hello there, reader.'.codeUnits) ...[0, c],
      ];
      _expectFormat(await _sniff(le), TextFormat.txt);
      _expectFormat(await _sniff(be), TextFormat.txt);
    });

    test('Windows-1252', () async {
      _expectFormat(await _sniff(_fixture('windows-1252.txt')), TextFormat.txt);
    });

    test('a legacy text made mostly of high bytes', () async {
      final bytes = [
        for (var i = 0; i < 300; i++) ...[0xC0 + i % 32, 0x20],
      ];
      _expectFormat(await _sniff(bytes), TextFormat.txt);
    });

    test('binary data named .txt is unknown', () async {
      _expectRefused(
        await _sniff(_fixture('binary-named.txt'), 'binary.txt'),
        TextRefusal.unknown,
      );
    });

    test('a web page is no text, whatever it is called', () async {
      for (final page in [
        '<!DOCTYPE html>\n<html><body>Too many requests</body></html>',
        '\uFEFF\r\n  <!doctype HTML PUBLIC "-//W3C//DTD HTML 4.01//EN">',
        '<HTML lang="en"><head></head></HTML>',
        '<html>\n',
      ]) {
        for (final name in ['dracula.epub', 'dracula.txt']) {
          _expectRefused(
            await _sniff(utf8.encode(page), name),
            TextRefusal.unknown,
          );
        }
      }
    });

    test('a text that only mentions or resembles markup is a text', () async {
      for (final text in [
        'How to write <html> by hand.\n',
        '<htmlish> is not a tag.\n',
        '<Enter HAMLET.>\n',
      ]) {
        _expectFormat(await _sniff(utf8.encode(text)), TextFormat.txt);
      }
    });

    test('a JPEG named .epub is unknown', () async {
      final jpeg = Uint8List.fromList([
        0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, //
        for (var i = 0; i < 100; i++) i * 7 % 256,
      ]);
      _expectRefused(await _sniff(jpeg, 'cover.epub'), TextRefusal.unknown);
    });

    test('over 2 percent control characters is not text', () async {
      final bytes = [for (var i = 0; i < 100; i++) i % 10 == 0 ? 1 : 0x61];
      _expectRefused(await _sniff(bytes), TextRefusal.unknown);
    });

    test('a single NUL byte is not text', () async {
      _expectRefused(
        await _sniff([...'hello world'.codeUnits, 0, ...'more'.codeUnits]),
        TextRefusal.unknown,
      );
    });
  });

  group('size', () {
    test('a zero-byte file is empty', () async {
      _expectRefused(await _sniff(const []), TextRefusal.empty);
    });

    test('exactly at the limit passes the size check', () async {
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/in/a.txt', CompanionTextLimits.maxFileBytes);
      // Zero bytes are binary: not too large, simply not text.
      _expectRefused(
        await sniffTextFormat(fs, '/in/a.txt'),
        TextRefusal.unknown,
      );
    });

    test('one byte over is refused from the size alone', () async {
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/in/a.epub', CompanionTextLimits.maxFileBytes + 1);
      final r = await sniffTextFormat(fs, '/in/a.epub');
      _expectRefused(r, TextRefusal.tooLarge);
      expect(fs.bytesRead['/in/a.epub'] ?? 0, 0);
      final refused = r as TextSniffRefused;
      expect(
        refused.message,
        'This file is too large to link (limit 104.9 MB)',
      );
      expect(refused.messageKey, 'companionText.fileTooLarge');
    });

    test('the message states the limit in the unit the app shows sizes in', () {
      expect(formatStorageSize(CompanionTextLimits.maxFileBytes), '104.9 MB');
      expect(
        TextRefusal.tooLarge.message,
        'This file is too large to link '
        '(limit ${formatStorageSize(CompanionTextLimits.maxFileBytes)})',
      );
    });

    test('150 MB is refused', () async {
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/in/a.epub', 150 * 1024 * 1024);
      _expectRefused(
        await sniffTextFormat(fs, '/in/a.epub'),
        TextRefusal.tooLarge,
      );
    });

    test('a huge file is never read beyond the prefix', () async {
      final fs = MemoryImportFileSystem()
        ..addGeneratedFile('/in/a.txt', 90 * 1024 * 1024);
      await sniffTextFormat(fs, '/in/a.txt');
      expect(
        fs.bytesRead['/in/a.txt'] ?? 0,
        lessThanOrEqualTo(sniffPrefixBytes),
      );
    });
  });

  group('unreadable and messages', () {
    test('a missing file is unreadable', () async {
      final fs = MemoryImportFileSystem();
      _expectRefused(
        await sniffTextFormat(fs, '/in/none'),
        TextRefusal.unreadable,
      );
    });

    test('a directory is unreadable', () async {
      final fs = MemoryImportFileSystem()..addFile('/in/d/x', const [1]);
      _expectRefused(
        await sniffTextFormat(fs, '/in/d'),
        TextRefusal.unreadable,
      );
    });

    test('messages match the spec', () {
      expect(TextRefusal.unknown.message, contains('EPUB, MOBI and TXT'));
      expect(TextRefusal.corrupt.message, 'This book could not be read');
    });
  });

  test('random and damaged bytes never throw (seeded fuzz)', () async {
    final random = Random(103);
    final seeds = [_fixture('sample-book.epub'), _mobi(), _epub()];
    for (var i = 0; i < 400; i++) {
      final Uint8List bytes;
      if (i.isEven) {
        bytes = Uint8List.fromList([
          for (var j = 0; j < random.nextInt(300); j++) random.nextInt(256),
        ]);
      } else {
        final base = Uint8List.fromList(seeds[i % seeds.length]);
        for (var k = 0; k < 4; k++) {
          base[random.nextInt(base.length)] = random.nextInt(256);
        }
        bytes = Uint8List.sublistView(base, 0, 1 + random.nextInt(base.length));
      }
      final r = await _sniff(bytes);
      expect(r, anyOf(isA<TextSniffed>(), isA<TextSniffRefused>()));
    }
  });
}
