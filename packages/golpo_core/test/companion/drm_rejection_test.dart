@Tags(['security'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import '../support/drm_fixtures.dart';
import '../support/epub_hostile_corpus.dart';
import '../support/import_test_file_systems.dart';

const _drmMessage = 'This book is protected by DRM and cannot be used in Golpo';

/// The guard writes real files, so EPUB checks run on a temporary
/// directory (the in-memory file system keeps no written bytes).
late Directory _tmp;

Future<DrmCheckResult> _epub(List<int> bytes) async {
  const fs = IoImportFileSystem();
  final archive = '${_tmp.path}/book.epub';
  File(archive).writeAsBytesSync(bytes);
  final staged = await const EpubArchiveGuard(
    fileSystem: fs,
    inflater: createIoZipInflater,
  ).extract(archivePath: archive, stagingDirectory: '${_tmp.path}/staging');
  expect(staged, isA<EpubArchiveStaged>(), reason: 'guard refused: $staged');
  return checkStagedEpubDrm(fs, staged as EpubArchiveStaged);
}

Future<DrmCheckResult> _mobi(Uint8List bytes) {
  final fs = MemoryImportFileSystem()..addFile('/picked/book.mobi', bytes);
  return checkMobiDrm(fs, '/picked/book.mobi');
}

DrmRejected _rejected(DrmCheckResult r, DrmProblem problem) {
  expect(r, isA<DrmRejected>(), reason: 'accepted');
  final rejected = r as DrmRejected;
  expect(rejected.problem, problem, reason: rejected.detail);
  return rejected;
}

void main() {
  setUp(() => _tmp = Directory.systemTemp.createTempSync('drm_test'));
  tearDown(() => _tmp.deleteSync(recursive: true));

  group('EPUB', () {
    test('a zero-byte encryption.xml is refused, not clear', () async {
      _rejected(
        await _epub(epubWithEncryptionBytes(const [0])),
        DrmProblem.encryptionFileMalformed,
      );
    });

    test('an EPUB without encryption.xml is accepted', () async {
      expect(await _epub(epubWithEntryNamed('OEBPS/x.xhtml')), isA<DrmClear>());
    });

    test('font obfuscation only (IDPF and Adobe) is accepted', () async {
      expect(
        await _epub(epubWithEncryptionXml(obfuscationOnlyXml())),
        isA<DrmClear>(),
      );
    });

    test('an empty encryption document is accepted', () async {
      expect(
        await _epub(epubWithEncryptionXml(encryptionXml(const []))),
        isA<DrmClear>(),
      );
    });

    test('obfuscation with an IDPF compression property is accepted', () {
      final xml = encryptionXml([
        '<enc:EncryptedData>'
            '<enc:EncryptionMethod Algorithm="$idpfFontObfuscation"/>'
            '<enc:CipherData><enc:CipherReference URI="f/a.WOFF"/></enc:CipherData>'
            '<enc:EncryptionProperties><enc:EncryptionProperty>'
            '<comp:Compression xmlns:comp="http://www.idpf.org/2016/encryption#compression" Method="8" OriginalLength="9"/>'
            '</enc:EncryptionProperty></enc:EncryptionProperties>'
            '</enc:EncryptedData>',
      ]);
      expect(checkEncryptionXml(utf8.encode(xml)), isA<DrmClear>());
    });

    test('an AES content entry is DRM with the spec message', () async {
      final r = _rejected(
        await _epub(epubWithEncryptionXml(adeptXml())),
        DrmProblem.epubContentEncryption,
      );
      expect(r.message, _drmMessage);
      expect(r.reason, TextRefusal.drmProtected);
    });

    test('one DRM entry among obfuscated fonts is DRM', () {
      final xml = encryptionXml([
        encryptedData(idpfFontObfuscation, 'f/a.otf'),
        encryptedData('http://www.w3.org/2001/04/xmlenc#aes128-cbc', 'c.xhtml'),
      ]);
      _rejected(
        checkEncryptionXml(utf8.encode(xml)),
        DrmProblem.epubContentEncryption,
      );
    });

    test('obfuscation algorithm on a non-font file is DRM', () {
      for (final uri in [
        'OEBPS/chapter1.xhtml',
        'OEBPS/cover.jpg',
        'noext',
        '',
      ]) {
        _rejected(
          checkEncryptionXml(
            utf8.encode(
              encryptionXml([encryptedData(idpfFontObfuscation, uri)]),
            ),
          ),
          DrmProblem.epubContentEncryption,
        );
      }
    });

    test('key material and embedded cipher values are DRM', () {
      for (final inner in [
        '<enc:EncryptedKey><enc:CipherData><enc:CipherValue>AAAA</enc:CipherValue></enc:CipherData></enc:EncryptedKey>',
        '<enc:EncryptedData><enc:EncryptionMethod Algorithm="$idpfFontObfuscation"/>'
            '<enc:KeyInfo/><enc:CipherData><enc:CipherReference URI="a.otf"/></enc:CipherData></enc:EncryptedData>',
        '<enc:EncryptedData><enc:EncryptionMethod Algorithm="$idpfFontObfuscation"/>'
            '<enc:CipherData><enc:CipherValue>AAAA</enc:CipherValue></enc:CipherData></enc:EncryptedData>',
        '<enc:EncryptedData><enc:CipherData><enc:CipherReference URI="a.otf"/></enc:CipherData></enc:EncryptedData>',
      ]) {
        _rejected(
          checkEncryptionXml(utf8.encode(encryptionXml([inner]))),
          DrmProblem.epubContentEncryption,
        );
      }
    });

    test('a different prefix or a default namespace is still read', () {
      const xml =
          '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
          'xmlns:x="http://www.w3.org/2001/04/xmlenc#">'
          '<x:EncryptedData><x:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes256-cbc"/>'
          '<x:CipherData><x:CipherReference URI="c.xhtml"/></x:CipherData></x:EncryptedData>'
          '</encryption>';
      _rejected(
        checkEncryptionXml(utf8.encode(xml)),
        DrmProblem.epubContentEncryption,
      );
    });

    group('malformed or oversized is refused, never "no DRM"', () {
      final cases = <String, List<int>>{
        'empty': const [],
        'not xml': utf8.encode('hello'),
        'truncated': utf8.encode(obfuscationOnlyXml()).sublist(0, 120),
        'mismatched tags': utf8.encode('<encryption><a></b></encryption>'),
        'wrong root': utf8.encode('<container/>'),
        'DOCTYPE': utf8.encode(
          encryptionXml(const [], prolog: '<!DOCTYPE encryption []>'),
        ),
        'recursive entities': utf8.encode(
          encryptionXml(
            [encryptedData(idpfFontObfuscation, 'a.otf')],
            prolog: '<!DOCTYPE encryption [<!ENTITY a "&b;&b;"><!ENTITY b "&a;&a;">]>',
          ).replaceFirst('a.otf', '&a;'),
        ),
        'unknown entity': utf8.encode(
          encryptionXml([encryptedData(idpfFontObfuscation, '&x;.otf')]),
        ),
        'two roots': utf8.encode('<encryption/><encryption/>'),
        'text after root': utf8.encode('<encryption/>junk'),
        'invalid UTF-8': [
          ...utf8.encode('<encryption a="'),
          0xFF,
          0x22,
          0x2F,
          0x3E,
        ],
        'UTF-16': const [0xFF, 0xFE, 0x3C, 0x00],
        'unquoted attribute': utf8.encode('<encryption a=b/>'),
        'deeply nested': utf8.encode(
          '<encryption>${'<a>' * 40}${'</a>' * 40}</encryption>',
        ),
      };
      for (final entry in cases.entries) {
        test(entry.key, () {
          final r = checkEncryptionXml(Uint8List.fromList(entry.value));
          expect(r, isA<DrmRejected>());
          expect(
            (r as DrmRejected).problem,
            DrmProblem.encryptionFileMalformed,
          );
          expect(r.reason, TextRefusal.corrupt);
        });
      }

      test('over the size limit', () async {
        // Pseudo-random bytes, so the guard's ratio limit does not refuse
        // the entry first.
        final big = utf8.encode(
          encryptionXml([
            '<!-- ${base64.encode(List.generate(CompanionTextLimits.maxEncryptionXmlBytes, (i) => (i * 2654435761) >> 7 & 0xFF))} -->',
          ]),
        );
        final r = await _epub(epubWithEncryptionBytes(big));
        _rejected(r, DrmProblem.encryptionFileTooLarge);
        expect((r as DrmRejected).reason, TextRefusal.archiveLimits);
      });

      test('through the archive reader a malformed file is refused', () async {
        _rejected(
          await _epub(epubWithEncryptionXml('<encryption>')),
          DrmProblem.encryptionFileMalformed,
        );
      });
    });
  });

  group('MOBI', () {
    test('encryption type 0 is clear', () async {
      expect(await _mobi(mobiFile()), isA<DrmClear>());
    });

    test('a PalmDOC (TEXtREAd) file is read the same way', () async {
      final b = mobiFile(encryption: 1)..setRange(60, 68, 'TEXtREAd'.codeUnits);
      _rejected(await _mobi(b), DrmProblem.mobiEncrypted);
    });

    for (final type in [1, 2, 0x100, 0xFFFF]) {
      test('encryption type $type is DRM with the spec message', () async {
        final r = _rejected(
          await _mobi(mobiFile(encryption: type)),
          DrmProblem.mobiEncrypted,
        );
        expect(r.message, _drmMessage);
      });
    }

    group('a truncated or inconsistent header is a rejection', () {
      final cases = <String, Uint8List>{
        'empty': Uint8List(0),
        'cut inside the PalmDB header': mobiFile(length: 50),
        'cut before the record list': mobiFile(length: 80),
        'cut inside the PalmDOC header': mobiFile(length: 78 + 16 + 2 + 5),
        'no records': mobiFile(records: 0),
        'record 0 inside the record list': mobiFile(record0: 20),
        'record 0 past the end': mobiFile(declaredRecord0: 0x7FFFFFFF),
        'record 0 at the very end': mobiFile(record0: 200, length: 200),
      };
      for (final entry in cases.entries) {
        test(entry.key, () async {
          _rejected(await _mobi(entry.value), DrmProblem.mobiTruncated);
        });
      }
    });

    test('a missing file is refused', () async {
      final r = await checkMobiDrm(MemoryImportFileSystem(), '/nope.mobi');
      _rejected(r, DrmProblem.unreadable);
    });
  });

  group('detection only', () {
    test('no key handling anywhere in the companion folder', () {
      final root = Directory(
        '${findRepoRoot().path}/packages/golpo_core/lib/src/companion',
      );
      final forbidden = RegExp(
        r'decrypt|unlock|passphrase|privatekey|secretkey|'
        r'decryption|keystore|keybytes|\baes\b|pointycastle|package:encrypt|'
        r'package:cryptography|package:crypto',
        caseSensitive: false,
      );
      final hits = <String>[];
      for (final file in root.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        var n = 0;
        for (final line in file.readAsLinesSync()) {
          n++;
          final code = line.contains('//')
              ? line.substring(0, line.indexOf('//'))
              : line;
          // The XML algorithm URIs name AES only in test data, never here.
          if (forbidden.hasMatch(code)) {
            hits.add('${file.path}:$n: $line');
          }
        }
      }
      expect(hits, isEmpty);
    });

    test('the DRM check source has no key or secret in its code', () {
      final source = File(
        '${findRepoRoot().path}/packages/golpo_core/lib/src/companion/'
        'ingest/drm_check.dart',
      ).readAsLinesSync();
      final code = source
          .where((l) => !l.trimLeft().startsWith('//'))
          .map((l) => l.contains('//') ? l.substring(0, l.indexOf('//')) : l)
          .join('\n');
      expect(
        code,
        isNot(
          matches(
            RegExp(r'\b(key|keys|secret|secrets)\b', caseSensitive: false),
          ),
        ),
      );
    });

    test('the public API of the check takes no key', () {
      // Checked by shape: the check functions take a file system and a
      // path, staged files or bytes, and return a verdict.
      const Future<DrmCheckResult> Function(ImportFileSystem, String) mobi =
          checkMobiDrm;
      const Future<DrmCheckResult> Function(ImportFileSystem, EpubArchiveStaged)
      epub = checkStagedEpubDrm;
      const DrmCheckResult Function(Uint8List) xml = checkEncryptionXml;
      expect([mobi, epub, xml], hasLength(3));
    });
  });
}
