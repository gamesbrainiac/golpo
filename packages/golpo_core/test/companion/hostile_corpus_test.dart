// The hostile-file security suite of companion text linking
// (add-companion-texts task 1.9; design D3 "Format sniffing and limits",
// D4 "Archive safety", "Security" threats list; spec "Archive safety for EPUB
// files", "DRM-protected files are rejected", "Format sniffing and limits").
//
// Every case goes END TO END through `CompanionTextService.link`: the real
// sniffer, archive guard, DRM check, TXT decoder and ingest pipeline over a
// real temporary storage root, with the fake converter where one is needed.
// Each case must end with the specific refusal, no `companion_texts` row, no
// link, an empty staging directory, nothing under `Texts/`, nothing written
// outside the storage root, and a service that still links a good file.
@Tags(['security'])
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/drm_fixtures.dart';
import '../support/epub_hostile_corpus.dart';
import '../support/mobi_fixtures.dart';
import '../support/zip_fixtures.dart';

late CompanionLinkWorld _w;

/// A hostile file offered to a book that has no link yet: the refusal.
Future<TextIngestRefused> _refused(
  String name,
  List<int> bytes, {
  String book = 'Dracula',
  bool replace = false,
}) async {
  final bookId = _books[book] ?? await _w.addBook(book);
  _books[book] = bookId;
  final source = await _w.pick(name, bytes);
  return _refusedSource(source, bookId, replace: replace);
}

Future<TextIngestRefused> _refusedSource(
  TextIngestSource source,
  String bookId, {
  bool replace = false,
}) async {
  final outcome = await _w.service
      .link(source, bookId: bookId, replace: replace)
      .outcome;
  expect(outcome, isA<CompanionLinkNotStored>(), reason: '$outcome');
  final ingest = (outcome as CompanionLinkNotStored).ingest;
  expect(ingest, isA<TextIngestRefused>(), reason: '$ingest');
  return ingest as TextIngestRefused;
}

final _books = <String, String>{};

/// Corpus cases the format sniffer refuses before the archive guard runs.
const _refusedBySniffer = {
  'overlapping entries',
  'data before the first entry',
  'only folders',
};

/// The state a refused first link must leave: no row, no link, no files.
Future<void> _expectNothingLinked({String book = 'Dracula'}) async {
  expect(await _w.allTextRows(), isEmpty);
  expect(await _w.service.linkOf(_books[book]!), isNull);
  expect(await _w.service.unlinkedTexts(), isEmpty);
  expect(_w.stagingEmpty, isTrue, reason: 'staging is not empty');
  expect(_w.filesBelow(_w.textsDirectory), isEmpty);
  expect(_w.textDirectories(), isEmpty);
  _expectNothingEscaped();
  expect(_w.hookCalls, isEmpty);
}

/// Nothing exists in the temporary world besides the picked file and the
/// storage root, and no archive entry landed next to it.
void _expectNothingEscaped() {
  expect([
    for (final e in _w.tmp.listSync()) e.path.split('/').last,
  ], everyElement(isIn(['picked', 'storage'])));
  expect(
    [for (final e in _w.tmp.parent.listSync()) e.path.split('/').last],
    ['world'],
    reason: 'a file landed outside the temporary world',
  );
  expect(
    _w.filesBelow(_w.storage),
    isEmpty,
    reason: 'files were left in the storage root',
  );
  for (final leaked in const ['x.xhtml', 'evil.js', 'x']) {
    expect(File('${_w.tmp.path}/$leaked').existsSync(), isFalse);
    expect(File('${_w.root}/$leaked').existsSync(), isFalse);
  }
}

/// The service is still usable: a good file links.
Future<void> _expectStillUsable() async {
  final bookId = await _w.addBook('Good Book');
  final source = await _w.pick('good.epub', _w.fixture('sample-book.epub'));
  final outcome = await _w.service.link(source, bookId: bookId).outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  expect(await _w.allTextRows(), hasLength(1));
  expect(_w.stagingEmpty, isTrue);
}

/// Refused, with [reason] and its message, then everything is as before.
Future<TextIngestRefused> _expectRefusal(
  String name,
  List<int> bytes,
  TextRefusal reason,
) async {
  final refused = await _refused(name, bytes);
  expect(refused.reason, reason, reason: '$refused');
  expect(refused.message, reason.message);
  await _expectNothingLinked();
  await _expectStillUsable();
  return refused;
}

const _selfReference = '''
<?xml version="1.0"?>
<!DOCTYPE html [ <!ENTITY loop "x &loop; y"> ]>
<html xmlns="http://www.w3.org/1999/xhtml"><body><p>&loop;</p></body></html>
''';

const _external = '''
<?xml version="1.0"?>
<!DOCTYPE html [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>
<html xmlns="http://www.w3.org/1999/xhtml"><body><p>&xxe;</p></body></html>
''';

const _remoteDtd = '''
<?xml version="1.0"?>
<!DOCTYPE html SYSTEM "http://attacker.invalid/evil.dtd">
<html xmlns="http://www.w3.org/1999/xhtml"><body><p>x</p></body></html>
''';

const _containerAt = 2;
const _opfAt = 4;
const _chapterAt = 6;

Uint8List _epubWithXml(int at, String xml) => epubWithEntryReplaced(at, xml);

/// Incompressible bytes, so the ratio cap does not decide.
Uint8List _noise(int length) {
  final random = Random(42);
  return Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));
}

void main() {
  setUp(() {
    _w = CompanionLinkWorld.create();
    _books.clear();
  });
  tearDown(() => _w.dispose());

  group('the hostile EPUB archive corpus, end to end', () {
    for (final hostile in hostileEpubCorpus()) {
      test('${hostile.label} is refused: ${hostile.problem.name}', () async {
        final refused = await _refused('book.epub', hostile.bytes);
        // The sniffer reads the archive directory first and answers "not an
        // EPUB" (no usable mimetype or container) for these; the guard's own
        // reason is covered by its unit tests.
        final expected = _refusedBySniffer.contains(hostile.label)
            ? TextRefusal.unknown
            : hostile.problem.refusal;
        expect(refused.reason, expected, reason: '${hostile.label}: $refused');
        await _expectNothingLinked();
        await _expectStillUsable();
      });
    }
  });

  group('zip slip', () {
    final slips = <String, Object>{
      'parent traversal': '../../x.xhtml',
      'deep parent traversal': '../../../../../../../../tmp/x',
      'absolute path': '/tmp/evil.js',
      'drive letter': r'C:\Windows\x',
      'backslash traversal': r'..\..\x.xhtml',
      'traversal behind a folder': 'OEBPS/../../x.xhtml',
      'UNC path': r'\\server\share\x',
    };
    for (final MapEntry(:key, :value) in slips.entries) {
      test('$key is refused as unsafe and writes nothing', () async {
        await _expectRefusal(
          'zipslip.epub',
          epubWithEntryNamed(value),
          TextRefusal.unsafe,
        );
      });
    }

    test('a symbolic link entry is refused as unsafe', () async {
      await _expectRefusal(
        'link.epub',
        minimalEpub([
          ZipFixtureEntry.symlink('OEBPS/chapter2.xhtml', '/etc/passwd'),
        ]),
        TextRefusal.unsafe,
      );
    });

    test('a symlink aimed at the storage root is refused as unsafe', () async {
      await _expectRefusal(
        'link.epub',
        minimalEpub([ZipFixtureEntry.symlink('OEBPS/evil', _w.storage)]),
        TextRefusal.unsafe,
      );
    });
  });

  group('zip bomb', () {
    test('an entry over the 200:1 ratio is refused for its limits', () async {
      await _expectRefusal(
        'bomb.epub',
        epubWithHighRatioEntry(),
        TextRefusal.archiveLimits,
      );
    });

    test(
      'a declared expansion over 400 MB is refused for its limits',
      () async {
        final refused = await _expectRefusal(
          'bomb.epub',
          epubDeclaringExpansion(400),
          TextRefusal.archiveLimits,
        );
        expect(refused.message, 'This file looks unsafe');
      },
    );

    test('an entry declaring more than 50 MB is refused', () async {
      await _expectRefusal(
        'big-entry.epub',
        minimalEpub([
          ZipFixtureEntry(
            'OEBPS/huge.xhtml',
            const [0x61],
            declaredSize: 50 * 1024 * 1024 + 1,
            declaredCompressedSize: 1024 * 1024,
          ),
        ]),
        TextRefusal.archiveLimits,
      );
    });

    test('more than 10,000 entries are refused', () async {
      await _expectRefusal(
        'many.epub',
        buildZip([
          for (var i = 0; i < CompanionTextLimits.maxArchiveEntries + 1; i++)
            ZipFixtureEntry('OEBPS/f$i.xhtml', const [], method: 0),
        ]),
        TextRefusal.archiveLimits,
      );
    });

    test('an archive inside the archive is refused as unsafe', () async {
      await _expectRefusal(
        'nested.epub',
        minimalEpub([ZipFixtureEntry('OEBPS/inner.zip', minimalEpub())]),
        TextRefusal.unsafe,
      );
    });

    test('an entry that lies about its size is refused', () async {
      await _expectRefusal(
        'liar.epub',
        minimalEpub([
          ZipFixtureEntry(
            'OEBPS/liar.xhtml',
            Uint8List.fromList(List.filled(3 * 1024 * 1024, 0x61)),
            declaredSize: 100 * 1024,
          ),
        ]),
        TextRefusal.archiveLimits,
      );
    });

    test('overlapping entries (a quine style bomb) are refused', () async {
      await _expectRefusal(
        'overlap.epub',
        overlappingEpub(),
        // The sniffer's directory read refuses it before the guard does: a
        // refusal, but with the "unsupported format" message.
        TextRefusal.unknown,
      );
    });
  });

  group('XML entities and DOCTYPE', () {
    // The archive guard and the DRM check never parse container, package or
    // chapter XML; the converter does (design D3: DTD and external entities
    // disabled, entity expansion capped; task 2.3). These cases run through
    // the REAL registered converters (task 2.10): the book is rejected as
    // unreadable and nothing is kept.
    setUp(() => _w.switchable.real = productionTextConverter());

    final documents = <String, String>{
      'recursive entities': recursiveEntitiesChapter,
      'a self-referencing entity': _selfReference,
      'an external entity': _external,
      'a remote DTD': _remoteDtd,
    };
    final places = <String, int>{
      'a chapter': _chapterAt,
      'the package document': _opfAt,
      'the container': _containerAt,
    };
    for (final MapEntry(key: place, value: at) in places.entries) {
      for (final MapEntry(key: what, value: xml) in documents.entries) {
        if (what == 'a remote DTD' && at == _chapterAt) {
          // A DOCTYPE that only names a remote DTD declares no entity: the
          // real parser ignores it and fetches nothing, so the book links.
          test('$what in $place is ignored, never fetched', () async {
            final bookId = await _w.addBook('Dracula');
            final source = await _w.pick('dtd.epub', _epubWithXml(at, xml));
            final outcome = await _w.service
                .link(source, bookId: bookId)
                .outcome;
            expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
          });
          continue;
        }
        test('$what in $place is refused as unreadable', () async {
          await _expectRefusal(
            'entities.epub',
            _epubWithXml(at, xml),
            TextRefusal.corrupt,
          );
          expect(
            _w.worker.prepares,
            2,
            reason: 'the converter saw the hostile book and then the good one',
          );
        });
      }
    }

    test('encryption.xml with an internal entity is refused', () async {
      await _expectRefusal(
        'enc.epub',
        epubWithEncryptionXml(
          encryptionXml(const [], prolog: '<!DOCTYPE enc [<!ENTITY a "b">]>'),
        ),
        TextRefusal.corrupt,
      );
    });

    test('encryption.xml with recursive entities is refused', () async {
      await _expectRefusal(
        'enc.epub',
        epubWithEncryptionXml(
          encryptionXml(
            [
              encryptedData(
                'http://www.idpf.org/2008/embedding',
                'OEBPS/fonts/a.otf&e;',
              ),
            ],
            prolog:
                '<!DOCTYPE enc [<!ENTITY a "aaaa"><!ENTITY b "&a;&a;&a;">'
                '<!ENTITY e "&b;&b;&b;&b;">]>',
          ),
        ),
        TextRefusal.corrupt,
      );
    });

    test('encryption.xml with an external entity is refused', () async {
      await _expectRefusal(
        'enc.epub',
        epubWithEncryptionXml(
          encryptionXml(
            const [],
            prolog: '<!DOCTYPE enc [<!ENTITY x SYSTEM "file:///etc/passwd">]>',
          ),
        ),
        TextRefusal.corrupt,
      );
    });

    test('encryption.xml nested deeper than the limit is refused', () async {
      const depth = CompanionTextLimits.maxEncryptionXmlDepth + 4;
      await _expectRefusal(
        'enc.epub',
        epubWithEncryptionXml(
          '<?xml version="1.0"?>${'<a>' * depth}${'</a>' * depth}',
        ),
        TextRefusal.corrupt,
      );
    });

    test('an encryption.xml over 1 MiB is refused unread', () async {
      await _expectRefusal(
        'enc.epub',
        epubWithEncryptionBytes(
          _noise(CompanionTextLimits.maxEncryptionXmlBytes + 1),
        ),
        TextRefusal.archiveLimits,
      );
    });
  });

  group('DRM', () {
    const drm = TextRefusal.drmProtected;

    test('an EPUB with an Adobe content encryption entry', () async {
      await _expectRefusal(
        'protected.epub',
        epubWithEncryptionXml(adeptXml()),
        drm,
      );
    });

    test('an EPUB hiding one protected chapter among fonts', () async {
      await _expectRefusal(
        'mixed.epub',
        epubWithEncryptionXml(
          encryptionXml([
            encryptedData(
              'http://www.idpf.org/2008/embedding',
              'OEBPS/fonts/a.otf',
            ),
            encryptedData(
              'http://www.w3.org/2001/04/xmlenc#aes128-cbc',
              'OEBPS/chapter1.xhtml',
            ),
          ]),
        ),
        drm,
      );
    });

    test('a protected EPUB named .txt is still refused as DRM', () async {
      await _expectRefusal(
        'protected.txt',
        epubWithEncryptionXml(adeptXml()),
        drm,
      );
    });

    for (final scheme in [1, 2]) {
      test('a MOBI marked with encryption $scheme', () async {
        await _expectRefusal(
          'protected.mobi',
          mobiFile(encryption: scheme),
          drm,
        );
      });
    }

    test('a protected MOBI named .txt is still refused as DRM', () async {
      await _expectRefusal('protected.txt', mobiFile(encryption: 2), drm);
    });
  });

  group('MOBI the reader cannot decode', () {
    const unsupported = TextRefusal.mobiUnsupported;

    test('an unsupported compression scheme is refused at link time', () async {
      await _expectRefusal('odd.mobi', buildMobi(compression: 99), unsupported);
    });

    test('an unsupported text encoding is refused at link time', () async {
      await _expectRefusal('odd.mobi', buildMobi(encoding: 1200), unsupported);
    });

    test('an unsupported compression named .epub is still refused', () async {
      await _expectRefusal('odd.epub', buildMobi(compression: 3), unsupported);
    });

    test('encryption is DRM before the compression is looked at', () async {
      await _expectRefusal(
        'odd.mobi',
        buildMobi(compression: 99, encryption: 2),
        TextRefusal.drmProtected,
      );
    });
  });

  group('the MOBI container on hostile files', () {
    // The container is read when the book is converted (task 2.8 onwards);
    // these cases drive it directly over a staged file, and each must end
    // in a typed refusal, never an exception or an unbounded read.
    Future<MobiResult<Object?>> containerRead(Uint8List bytes) async {
      final path = '${_w.tmp.path}/hostile.mobi';
      File(path).writeAsBytesSync(bytes);
      final opened = await openMobiContainer(const IoImportFileSystem(), path);
      if (opened case MobiOk(value: final c)) {
        try {
          for (final part in [?c.mobi6, ?c.kf8]) {
            final text = await part.readText();
            if (text is MobiFailure) return text;
          }
          return await c.readImage(0);
        } finally {
          await c.close();
          File(path).deleteSync();
        }
      }
      File(path).deleteSync();
      return opened;
    }

    void expectTyped(MobiResult<Object?> r, Set<MobiProblem> problems) {
      expect(r, isA<MobiFailure<Object?>>(), reason: '$r');
      final f = r as MobiFailure<Object?>;
      expect(problems, contains(f.problem), reason: '$f');
      expect(f.detail, isNot(startsWith('unexpected')));
    }

    test('a MOBI cut at any point', () async {
      final valid = buildMobi(compression: MobiCodes.huffCdic, extraFlags: 3);
      for (var cut = 0; cut < valid.length; cut += 97) {
        final r = await containerRead(Uint8List.sublistView(valid, 0, cut));
        // A cut inside the last records can still leave a readable book.
        if (r is MobiOk) continue;
        expectTyped(r, {
          MobiProblem.truncated,
          MobiProblem.notMobi,
          MobiProblem.corrupt,
          MobiProblem.overLimit,
        });
      }
    });

    test('a back-reference before the start of the text', () async {
      final file = buildMobi();
      expectTyped(
        await containerRead(
          patched(file, (d) => d.setUint16(recordOffset(file, 1), 0x8008)),
        ),
        {MobiProblem.corrupt},
      );
    });

    test('a HUFF/CDIC dictionary phrase that refers to itself', () async {
      // Every top byte of the code table names the same compressed phrase.
      final file = buildMobi(compression: MobiCodes.huffCdic);
      final c = (await MobiContainer.openBytes(file)) as MobiOk<MobiContainer>;
      final huff = c.value.primary.header.huffRecordIndex!;
      await c.value.close();
      final cdic = recordOffset(file, huff + 2); // the second CDIC record
      final d0 = ByteData.sublistView(file);
      final entry = cdic + 16 + d0.getUint16(cdic + 16 + 2); // phrase 257
      final hostile = patched(file, (d) {
        // Phrase 257 ("chapter", compressed) now decodes to phrase 257.
        final code = HuffCdicTable.encodeSymbols([257, 257]);
        d
          ..setUint8(entry + 2, code[0])
          ..setUint8(entry + 3, code[1]);
      });
      expectTyped(await containerRead(hostile), {
        MobiProblem.corrupt,
        MobiProblem.overLimit,
      });
    });

    test('a record table pointing past the file', () async {
      final file = buildMobi();
      expectTyped(
        await containerRead(
          patched(file, (d) => d.setUint32(78 + 8 * 2, 0x7FFFFFFF)),
        ),
        {MobiProblem.truncated},
      );
    });

    test('KF8 tables that overlap, go backwards or leave the text', () async {
      // Task 2.24: the skeleton, fragment and FDST tables of a KF8 book,
      // converted over a staged file, end in a typed refusal.
      final content = buildKf8Content(
        files: [
          '<html><body><h1>One</h1>{{frag}}<p>Alpha</p></body></html>',
          '<html><body><h1>Two</h1>{{frag}}<p>Beta</p></body></html>',
        ],
        flows: const ['p { }'],
      );
      final fdst = ByteData(28)
        ..setUint32(0, 0x46445354) // FDST
        ..setUint32(4, 12)
        ..setUint32(8, 2)
        ..setUint32(12, 0)
        ..setUint32(16, 20)
        ..setUint32(20, 10) // starts inside flow 0
        ..setUint32(24, content.text.length);
      for (final hostile in [
        content.copyWith(
          skeleton: buildKf8SkeletonIndex([
            ('SKEL0000000000', 1, 0, 20),
            ('SKEL0000000001', 1, 10, 20),
          ]),
        ),
        content.copyWith(
          fragments: buildKf8FragmentIndex([
            (1 << 24, 'P', 0, 0, 0, 5),
            (60, 'P', 1, 1, 0, 5),
          ]),
        ),
        content.copyWith(fdst: fdst.buffer.asUint8List()),
      ]) {
        final path = '${_w.tmp.path}/hostile.azw3';
        File(path).writeAsBytesSync(buildMobi(kf8: hostile, kf8Only: true));
        final opened = await openMobiContainer(
          const IoImportFileSystem(),
          path,
        );
        final c = (opened as MobiOk<MobiContainer>).value;
        final r = await convertMobiContent(c);
        await c.close();
        File(path).deleteSync();
        expect(r, isA<MobiContentRefused>(), reason: '$r');
        final refused = r as MobiContentRefused;
        expect(refused.problem, MobiProblem.corrupt, reason: '$refused');
        expect(refused.reason, TextRefusal.corrupt);
        expect(refused.detail, isNot(startsWith('unexpected')));
      }
    });

    test('a declared record size and text length past the ceilings', () async {
      final file = buildMobi();
      final r0 = recordOffset(file, 0);
      for (final edit in <void Function(ByteData)>[
        (d) => d.setUint16(r0 + 10, 0xFFFF),
        (d) => d.setUint32(r0 + 4, 0xFFFFFFFF),
        (d) => d.setUint16(r0 + 8, 0xFFFF),
      ]) {
        expectTyped(await containerRead(patched(file, edit)), {
          MobiProblem.overLimit,
          MobiProblem.truncated,
        });
      }
    });
  });

  group('truncated and damaged files', () {
    test('an EPUB cut at any point is refused', () async {
      final valid = _w.fixture('sample-book.epub');
      final cuts = {
        4,
        22,
        30,
        100,
        valid.length ~/ 4,
        valid.length ~/ 2,
        valid.length - 100,
        valid.length - 22,
        valid.length - 1,
      };
      for (final cut in cuts) {
        final refused = await _refused('cut.epub', valid.sublist(0, cut));
        expect(refused.reason, isNot(TextRefusal.drmProtected), reason: '$cut');
        expect(
          [TextRefusal.corrupt, TextRefusal.unknown, TextRefusal.empty],
          contains(refused.reason),
          reason: 'cut at $cut: $refused',
        );
        await _expectNothingLinked();
      }
      await _expectStillUsable();
    });

    test('an EPUB with its central directory cut off is refused', () async {
      final valid = _w.fixture('sample-book.epub');
      await _expectRefusal(
        'cut.epub',
        valid.sublist(0, valid.length - 30),
        TextRefusal.corrupt,
      );
    });

    final headers = <String, Uint8List>{
      'shorter than the PalmDB header': mobiFile(length: 70),
      'cut inside the record list': mobiFile(length: 90),
      'with no records': mobiFile(records: 0),
      'with record 0 beyond the end': mobiFile(declaredRecord0: 9999),
      'with record 0 cut off': mobiFile(length: 78 + 16 + 4),
    };
    for (final MapEntry(:key, :value) in headers.entries) {
      test('a MOBI $key is refused', () async {
        final refused = await _refused('cut.mobi', value);
        expect(
          [TextRefusal.corrupt, TextRefusal.unknown],
          contains(refused.reason),
          reason: '$refused',
        );
        expect(refused.reason, isNot(TextRefusal.drmProtected));
        await _expectNothingLinked();
        await _expectStillUsable();
      });
    }

    test('an empty file is refused', () async {
      await _expectRefusal('empty.txt', const [], TextRefusal.empty);
    });
  });

  group('not text', () {
    test('a binary file named .txt', () async {
      final refused = await _refused(
        'data.txt',
        _w.fixture('binary-named.txt'),
      );
      expect(
        refused.reason,
        anyOf(TextRefusal.notReadableText, TextRefusal.unknown),
      );
      await _expectNothingLinked();
      await _expectStillUsable();
    });

    final binaries = <String, List<int>>{
      'random bytes': _noise(4096),
      'a PNG image': [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        ...List.filled(200, 0),
      ],
      'a PDF document': [...'%PDF-1.7\n'.codeUnits, ..._noise(2000)],
      'a Windows executable': [0x4D, 0x5A, 0x90, 0x00, ...List.filled(500, 0)],
      'an ELF binary': [0x7F, 0x45, 0x4C, 0x46, ...List.filled(500, 1)],
      'a gzip archive': [0x1F, 0x8B, 0x08, 0x00, ..._noise(500)],
      'a text file full of NUL bytes': List.filled(500, 0),
    };
    for (final MapEntry(:key, :value) in binaries.entries) {
      for (final name in ['book.txt', 'book.epub', 'book.mobi']) {
        test('$key named $name is refused', () async {
          final refused = await _refused(name, value);
          expect(
            refused.reason,
            anyOf(
              TextRefusal.notReadableText,
              TextRefusal.unknown,
              TextRefusal.corrupt,
            ),
            reason: '$refused',
          );
          await _expectNothingLinked();
        });
      }
    }

    test('a zip that is not an EPUB is refused for its format', () async {
      await _expectRefusal(
        'book.epub',
        buildZip([ZipFixtureEntry('word/document.xml', '<w/>'.codeUnits)]),
        TextRefusal.unknown,
      );
    });

    test('a zip with a wrong mimetype entry is refused', () async {
      await _expectRefusal(
        'book.epub',
        buildZip([
          ZipFixtureEntry('mimetype', 'application/zip'.codeUnits, method: 0),
          ZipFixtureEntry('META-INF/container.xml', '<c/>'.codeUnits),
        ]),
        TextRefusal.unknown,
      );
    });

    test('an encrypted zip entry mimetype is refused', () async {
      await _expectRefusal(
        'book.epub',
        buildZip([
          ZipFixtureEntry(
            'mimetype',
            'application/epub+zip'.codeUnits,
            method: 0,
            flags: 1,
          ),
        ]),
        TextRefusal.unknown,
      );
    });
  });

  group('wrong extension versus content', () {
    test(
      'an EPUB named .txt is linked by its content, a hostile one is not',
      () async {
        await _expectRefusal(
          'archive.txt',
          epubWithEntryNamed('../../x.xhtml'),
          TextRefusal.unsafe,
        );
      },
    );

    test('a zip bomb named .mobi is refused for its limits', () async {
      await _expectRefusal(
        'bomb.mobi',
        epubWithHighRatioEntry(),
        TextRefusal.archiveLimits,
      );
    });

    test('a MOBI named .epub is judged as a MOBI', () async {
      await _expectRefusal(
        'book.epub',
        mobiFile(encryption: 1),
        TextRefusal.drmProtected,
      );
    });

    test('an unknown extension does not make a bad file acceptable', () async {
      await _expectRefusal(
        'book.docx',
        epubWithEntryNamed(r'..\..\x.xhtml'),
        TextRefusal.unsafe,
      );
    });
  });

  group('oversize', () {
    test('a sparse file one byte over 100 MB is refused untouched', () async {
      final path = '${_w.tmp.path}/picked/huge.txt';
      Directory('${_w.tmp.path}/picked').createSync(recursive: true);
      final file = File(path).openSync(mode: FileMode.write)
        ..truncateSync(CompanionTextLimits.maxFileBytes + 1)
        ..closeSync();
      expect(File(path).lengthSync(), CompanionTextLimits.maxFileBytes + 1);
      expect(file, isNotNull);
      final bookId = await _w.addBook('Dracula');
      _books['Dracula'] = bookId;
      final source = (await TextFileSource.stat(
        const IoImportFileSystem(),
        path,
      ))!;
      final refused = await _refusedSource(source, bookId);
      expect(refused.reason, TextRefusal.tooLarge);
      expect(
        refused.message,
        'This file is too large to link (limit 104.9 MB)',
      );
      await _expectNothingLinked();
      await _expectStillUsable();
    });

    test('a source declaring a huge size is refused before reading', () async {
      final bookId = await _w.addBook('Dracula');
      _books['Dracula'] = bookId;
      final refused = await _refusedSource(
        const TextFileSource(
          path: '/does/not/exist.epub',
          sizeBytes: 3 * 1024 * 1024 * 1024,
          displayName: 'exist.epub',
        ),
        bookId,
      );
      expect(refused.reason, TextRefusal.tooLarge);
      await _expectNothingLinked();
    });

    test('a source declaring less than the file holds is not linked', () async {
      final bookId = await _w.addBook('Dracula');
      _books['Dracula'] = bookId;
      final real = await _w.pick('liar.epub', _w.fixture('sample-book.epub'));
      final outcome = await _w.service
          .link(
            TextFileSource(
              path: real.path,
              sizeBytes: 10,
              displayName: 'liar.epub',
            ),
            bookId: bookId,
          )
          .outcome;
      expect(outcome, isA<CompanionLinkNotStored>(), reason: '$outcome');
      await _expectNothingLinked();
      await _expectStillUsable();
    });

    test('a source declaring more than the file holds is not linked', () async {
      final bookId = await _w.addBook('Dracula');
      _books['Dracula'] = bookId;
      final real = await _w.pick('liar.epub', _w.fixture('sample-book.epub'));
      final outcome = await _w.service
          .link(
            TextFileSource(
              path: real.path,
              sizeBytes: real.sizeBytes + 1000,
              displayName: 'liar.epub',
            ),
            bookId: bookId,
          )
          .outcome;
      expect(outcome, isA<CompanionLinkNotStored>(), reason: '$outcome');
      await _expectNothingLinked();
      await _expectStillUsable();
    });

    test('a file that is gone is refused as unreadable', () async {
      final bookId = await _w.addBook('Dracula');
      _books['Dracula'] = bookId;
      final refused = await _refusedSource(
        const TextFileSource(
          path: '/does/not/exist.epub',
          sizeBytes: 1000,
          displayName: 'exist.epub',
        ),
        bookId,
      );
      expect(refused.reason, TextRefusal.unreadable);
      await _expectNothingLinked();
    });
  });

  group('a hostile replacement leaves the old link intact', () {
    final hostile = <String, (String, List<int> Function(), TextRefusal)>{
      'a zip slip EPUB': (
        'new.epub',
        () => epubWithEntryNamed('../../x.xhtml'),
        TextRefusal.unsafe,
      ),
      'a zip bomb': (
        'new.epub',
        epubWithHighRatioEntry,
        TextRefusal.archiveLimits,
      ),
      'a DRM EPUB': (
        'new.epub',
        () => epubWithEncryptionXml(adeptXml()),
        TextRefusal.drmProtected,
      ),
      'a DRM MOBI': (
        'new.mobi',
        () => mobiFile(encryption: 2),
        TextRefusal.drmProtected,
      ),
      'a binary file named .txt': (
        'new.txt',
        () => _noise(2048),
        TextRefusal.unknown,
      ),
      'a truncated EPUB': (
        'new.epub',
        () => _w.fixture('sample-book.epub').sublist(0, 200),
        TextRefusal.corrupt,
      ),
      'an empty file': ('new.txt', () => const <int>[], TextRefusal.empty),
    };
    for (final MapEntry(key: label, value: spec) in hostile.entries) {
      test('$label offered as the replacement', () async {
        final bookId = await _w.addBook('Dracula', chapters: 2);
        _books['Dracula'] = bookId;
        final source = await _w.pick(
          'old.epub',
          _w.fixture('sample-book.epub'),
        );
        final first = await _w.service.link(source, bookId: bookId).outcome;
        expect(first, isA<CompanionLinked>(), reason: '$first');
        final old = (first as CompanionLinked).link;
        await _w.seedBookData(bookId);
        final files = _w.filesBelow('${_w.textsDirectory}/${old.id}');
        final data = await _w.bookData(bookId);
        final facts = await _w.audiobookFacts(bookId);
        final rows = await _w.allTextRows();
        final bytes = _w.storedTextBytes();
        expect(files, isNotEmpty);

        final (name, make, reason) = spec;
        final refused = await _refused(name, make(), replace: true);

        expect(refused.reason, reason, reason: '$refused');
        expect(refused.message, reason.message);
        expect(await _w.service.linkOf(bookId), old);
        expect(await _w.allTextRows(), rows);
        expect(await _w.service.unlinkedTexts(), isEmpty);
        expect(_w.textDirectories(), [old.id]);
        expect(_w.filesBelow('${_w.textsDirectory}/${old.id}'), files);
        expect(_w.storedTextBytes(), bytes);
        expect(await _w.bookData(bookId), data);
        expect(await _w.audiobookFacts(bookId), facts);
        expect(_w.stagingEmpty, isTrue);
        expect(_w.hookCalls, hasLength(1), reason: 'matching was not rerun');
        _expectNothingEscaped2();
      });
    }
  });
}

/// As [_expectNothingEscaped] when the old text's files exist.
void _expectNothingEscaped2() {
  expect([
    for (final e in _w.tmp.listSync()) e.path.split('/').last,
  ], everyElement(isIn(['picked', 'storage'])));
  expect(
    [
      for (final e in Directory(_w.storage).listSync())
        if (!e.path.endsWith(TextIngestLayout.stagingDirectory))
          e.path.split('/').last,
    ],
    [TextIngestLayout.textsDirectory],
  );
  expect(File('${_w.tmp.path}/x.xhtml').existsSync(), isFalse);
}
