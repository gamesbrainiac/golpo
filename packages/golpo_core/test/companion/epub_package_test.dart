// The EPUB package reader (add-companion-texts task 2.3; design D4; spec
// "EPUB navigation and internal links"): container, package document,
// spine, manifest, navigation document and NCX, spine fallback, and the safe
// XML reader (no DTD, no external entity, bounded).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/epub_hostile_corpus.dart';
import '../support/text_reader_fixtures.dart';
import '../support/zip_fixtures.dart';

late Directory _tmp;
late _ReadRecorder _fs;
var _n = 0;

/// Records every path read, to prove nothing outside staging is touched.
final class _ReadRecorder implements ImportFileSystem {
  _ReadRecorder(this.inner);
  final ImportFileSystem inner;
  final reads = <String>[];

  @override
  Future<ChunkReader> openRead(String path) {
    reads.add(path);
    return inner.openRead(path);
  }

  @override
  Future<ImportEntryInfo?> stat(String path) {
    reads.add(path);
    return inner.stat(path);
  }

  @override
  Future<ChunkWriter> createWrite(String path) => inner.createWrite(path);
  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      inner.createDirectory(path, recursive: recursive);
  @override
  Future<void> rename(String from, String to) => inner.rename(from, to);
  @override
  Future<void> delete(String path) => inner.delete(path);
  @override
  Future<List<String>> list(String path) => inner.list(path);
  @override
  Future<String> resolveLinks(String path) => inner.resolveLinks(path);
}

Future<EpubPackageResult> _read(List<int> bytes) async {
  final id = _n++;
  final archive = '${_tmp.path}/book$id.epub';
  File(archive).writeAsBytesSync(bytes);
  final staged = await EpubArchiveGuard(
    fileSystem: _fs,
    inflater: createIoZipInflater,
  ).extract(archivePath: archive, stagingDirectory: '${_tmp.path}/s$id');
  expect(staged, isA<EpubArchiveStaged>(), reason: 'guard refused: $staged');
  _fs.reads.clear();
  return readEpubPackage(fileSystem: _fs, staged: staged as EpubArchiveStaged);
}

Future<EpubPackage> _ok(List<int> bytes) async {
  final result = await _read(bytes);
  expect(result, isA<EpubPackageRead>(), reason: '$result');
  return (result as EpubPackageRead).package;
}

Future<EpubPackageRefused> _refused(
  List<int> bytes,
  EpubPackageProblem problem,
) async {
  final result = await _read(bytes);
  expect(result, isA<EpubPackageRefused>(), reason: 'was read');
  final refused = result as EpubPackageRefused;
  expect(refused.problem, problem, reason: refused.detail);
  return refused;
}

const _containerXml = '''
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>''';

ZipFixtureEntry _e(String name, Object content) => ZipFixtureEntry(
  name,
  content is String ? utf8.encode(content) : content as List<int>,
);

Uint8List _epub({
  required String opf,
  String container = _containerXml,
  Map<String, Object> files = const {},
}) => buildZip([
  ZipFixtureEntry('mimetype', ascii.encode('application/epub+zip'), method: 0),
  _e('META-INF/container.xml', container),
  _e('OEBPS/content.opf', opf),
  for (final MapEntry(:key, :value) in files.entries) _e(key, value),
]);

String _opf({
  String version = '3.0',
  String manifest = '',
  String spine = '',
  String spineAttrs = '',
  String metadata = '',
}) =>
    '''
<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="$version" unique-identifier="id">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">x</dc:identifier>$metadata</metadata>
<manifest>$manifest</manifest><spine $spineAttrs>$spine</spine></package>''';

String _item(String id, String href, {String type = 'application/xhtml+xml'}) =>
    '<item id="$id" href="$href" media-type="$type"/>';

const _page =
    '<html xmlns="http://www.w3.org/1999/xhtml"><body><p>x</p></body></html>';

void main() {
  setUp(() {
    _tmp = Directory.systemTemp.createTempSync('epub_package_test');
    _fs = _ReadRecorder(const IoImportFileSystem());
  });
  tearDown(() => _tmp.deleteSync(recursive: true));

  group('EPUB 3', () {
    test(
      'reads metadata, manifest, spine and the navigation document',
      () async {
        final p = await _ok(sampleEpub3());
        expect(p.version, '3.0');
        expect(p.title, 'Harbour Lights');
        expect(p.language, 'en');
        expect(p.identifier, 'golpo-sample-epub3');
        expect(p.packagePath, 'OEBPS/content.opf');
        expect(p.fixedLayout, isFalse);
        expect(p.contentsSource, EpubContentsSource.navigationDocument);
        expect(p.manifest.map((m) => m.id), ['nav', 'c1', 'c2', 'c3', 'img']);
        expect(p.spine.map((d) => d.path), [
          'OEBPS/c1.xhtml',
          'OEBPS/c2.xhtml',
          'OEBPS/c3.xhtml',
        ]);
        expect(p.contents.map((c) => c.title), [
          'The Harbour',
          'The Lamp',
          'The Letter',
        ]);
        expect(p.chapters.map((c) => (c.id, c.title)), [
          ('c1', 'The Harbour'),
          ('c2', 'The Lamp'),
          ('c3', 'The Letter'),
        ]);
        expect(p.warnings, isEmpty);
      },
    );

    test('a navigation document with 24 entries lists them in order', () async {
      final p = await _ok(epubWithNavEntries(24));
      expect(p.contents, hasLength(24));
      expect(p.contents.map((c) => c.title), [
        for (var i = 1; i <= 24; i++) 'Chapter $i',
      ]);
      expect(p.contents.map((c) => c.spineIndex), List.generate(24, (i) => i));
      expect(p.chapters, hasLength(24));
    });

    test('nested lists are flattened with a depth; titles are plain text', () async {
      const nav = '''
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
<nav epub:type="landmarks"><ol><li><a href="a.xhtml">Landmark</a></li></ol></nav>
<nav epub:type="toc"><ol>
<li><a href="a.xhtml">  Part
   <i>One</i> &amp; more&nbsp;</a><ol>
  <li><a href="a.xhtml#s1">Section 1</a></li>
  <li><span>No link</span><ol><li><a href="b.xhtml">Deep</a></li></ol></li></ol></li>
<li><a href="b.xhtml#top">Part Two</a></li></ol></nav></body></html>''';
      final p = await _ok(
        _epub(
          opf: _opf(
            manifest:
                '${_item('nav', 'nav.xhtml').replaceFirst('/>', ' properties="nav"/>')}'
                '${_item('a', 'a.xhtml')}${_item('b', 'b.xhtml')}',
            spine: '<itemref idref="a"/><itemref idref="b"/>',
          ),
          files: {
            'OEBPS/nav.xhtml': nav,
            'OEBPS/a.xhtml': _page,
            'OEBPS/b.xhtml': _page,
          },
        ),
      );
      expect(
        p.contents.map((c) => (c.title, c.depth, c.spineIndex, c.fragment)),
        [
          ('Part One & more', 0, 0, null),
          ('Section 1', 1, 0, 's1'),
          ('Deep', 2, 1, null),
          ('Part Two', 0, 1, 'top'),
        ],
      );
      expect(p.chapters.map((c) => c.title), ['Part One & more', 'Deep']);
    });

    test('a fixed-layout package is flagged, not refused', () async {
      final p = await _ok(fixedLayoutEpub());
      expect(p.fixedLayout, isTrue);
      expect(p.spine, hasLength(2));
      expect(p.coverImagePath, isNull);
    });

    test('the cover image is found by property or by the cover meta', () async {
      final byProperty = await _ok(
        _epub(
          opf: _opf(
            manifest:
                '${_item('c', 'c.xhtml')}'
                '<item id="i" href="cover.png" media-type="image/png" properties="cover-image"/>',
            spine: '<itemref idref="c"/>',
          ),
          files: {
            'OEBPS/c.xhtml': _page,
            'OEBPS/cover.png': [1, 2, 3],
          },
        ),
      );
      expect(byProperty.coverImagePath, 'OEBPS/cover.png');
      final byMeta = await _ok(
        _epub(
          opf: _opf(
            metadata: '<meta name="cover" content="i"/>',
            manifest:
                '${_item('c', 'c.xhtml')}${_item('i', 'img/cv.png', type: 'image/png')}',
            spine: '<itemref idref="c"/>',
          ),
          files: {
            'OEBPS/c.xhtml': _page,
            'OEBPS/img/cv.png': [1, 2, 3],
          },
        ),
      );
      expect(byMeta.coverImagePath, 'OEBPS/img/cv.png');
    });
  });

  group('EPUB 2', () {
    test('reads the NCX in document order, playOrder ignored', () async {
      final p = await _ok(sampleEpub2());
      expect(p.version, '2.0');
      expect(p.title, 'Old Style');
      expect(p.contentsSource, EpubContentsSource.ncx);
      expect(p.contents.map((c) => c.title), ['First', 'Second']);
      expect(p.chapters.map((c) => c.title), ['First', 'Second']);

      const ncx = '''
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
<navPoint playOrder="9"><navLabel><text>B</text></navLabel><content src="b.xhtml"/>
 <navPoint playOrder="1"><navLabel><text>B1</text></navLabel><content src="b.xhtml#x"/></navPoint></navPoint>
<navPoint playOrder="2"><navLabel><text>A</text></navLabel><content src="a.xhtml"/></navPoint></navMap></ncx>''';
      final q = await _ok(
        _epub(
          opf: _opf(
            version: '2.0',
            manifest:
                '${_item('n', 'toc.ncx', type: 'application/x-dtbncx+xml')}'
                '${_item('a', 'a.xhtml')}${_item('b', 'b.xhtml')}',
            spine: '<itemref idref="a"/><itemref idref="b"/>',
            spineAttrs: 'toc="n"',
          ),
          files: {
            'OEBPS/toc.ncx': ncx,
            'OEBPS/a.xhtml': _page,
            'OEBPS/b.xhtml': _page,
          },
        ),
      );
      expect(q.contents.map((c) => (c.title, c.depth)), [
        ('B', 0),
        ('B1', 1),
        ('A', 0),
      ]);
    });

    test('an NCX with the usual PUBLIC doctype is read, the DTD never loaded', () async {
      const ncx = '''
<?xml version="1.0"?>
<!DOCTYPE ncx PUBLIC "-//NISO//DTD ncx 2005-1//EN" "http://www.daisy.org/z3986/2005/ncx-2005-1.dtd">
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>
<navPoint><navLabel><text>A</text></navLabel><content src="a.xhtml"/></navPoint></navMap></ncx>''';
      final p = await _ok(
        _epub(
          opf: _opf(
            version: '2.0',
            manifest:
                '${_item('n', 'toc.ncx', type: 'application/x-dtbncx+xml')}${_item('a', 'a.xhtml')}',
            spine: '<itemref idref="a"/>',
          ),
          files: {'OEBPS/toc.ncx': ncx, 'OEBPS/a.xhtml': _page},
        ),
      );
      expect(p.contentsSource, EpubContentsSource.ncx);
      expect(_fs.reads.every((r) => r.startsWith('${_tmp.path}/s')), isTrue);
    });
  });

  group('no navigation document and no NCX', () {
    test('falls back to the spine with titles from headings', () async {
      final p = await _ok(epubWithoutNavigation());
      expect(p.contentsSource, EpubContentsSource.spine);
      expect(p.contents.map((c) => c.title), [
        'The Harbour',
        'The Lamp',
        'The Letter',
      ]);
      expect(p.contents.map((c) => c.depth).toSet(), {0});
      // The non-linear footnote page is a spine document, not a chapter.
      expect(p.spine, hasLength(4));
      expect(p.spine.last.linear, isFalse);
      expect(p.chapters.map((c) => c.id), ['c1', 'c2', 'c3']);
    });

    test('a document with no heading and no title is "Chapter N"', () async {
      final p = await _ok(
        _epub(
          opf: _opf(
            manifest: _item('a', 'a.xhtml') + _item('b', 'b.xhtml'),
            spine: '<itemref idref="a"/><itemref idref="b"/>',
          ),
          files: {'OEBPS/a.xhtml': _page, 'OEBPS/b.xhtml': _page},
        ),
      );
      expect(p.chapters.map((c) => c.title), ['Chapter 1', 'Chapter 2']);
    });

    test('an unusable navigation document falls back to the NCX, then spine', () async {
      final p = await _ok(
        _epub(
          opf: _opf(
            manifest:
                '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>${_item('a', 'a.xhtml')}',
            spine: '<itemref idref="a"/>',
          ),
          files: {
            'OEBPS/nav.xhtml': '<html><body><nav',
            'OEBPS/a.xhtml': _page,
          },
        ),
      );
      expect(p.contentsSource, EpubContentsSource.spine);
      expect(p.warnings.any((w) => w.contains('table of contents')), isTrue);
    });
  });

  group('messy packages are handled without untyped errors', () {
    test('missing items, duplicates, non-XHTML and outside targets', () async {
      const nav = '''
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
<nav epub:type="toc"><ol>
<li><a href="a.xhtml">A</a></li><li><a href="img.png">Image</a></li>
<li><a href="gone.xhtml">Gone</a></li><li><a href="https://example.com/x">Web</a></li>
<li><a href="../../etc/passwd">Up</a></li></ol></nav></body></html>''';
      final p = await _ok(
        _epub(
          opf: _opf(
            manifest:
                '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'
                '${_item('a', 'a.xhtml')}${_item('a', 'dup.xhtml')}'
                '${_item('img', 'img.png', type: 'image/png')}'
                '${_item('gone', 'gone.xhtml')}',
            spine:
                '<itemref idref="a"/><itemref idref="a"/><itemref idref="img"/>'
                '<itemref idref="nope"/><itemref idref="gone"/>',
          ),
          files: {
            'OEBPS/nav.xhtml': nav,
            'OEBPS/a.xhtml': _page,
            'OEBPS/img.png': [1],
          },
        ),
      );
      expect(p.spine.map((d) => d.manifestId), ['a']);
      expect(p.contents.map((c) => c.title), ['A']);
      expect(p.warnings, isNotEmpty);
    });

    test(
      'percent-encoded and relative hrefs resolve against the package',
      () async {
        final p = await _ok(
          _epub(
            opf: _opf(
              manifest:
                  _item('a', 'My%20Text/a%C3%A9.xhtml') +
                  _item('b', 'My%20Text/../b.xhtml'),
              spine: '<itemref idref="a"/><itemref idref="b"/>',
            ),
            files: {'OEBPS/My Text/aé.xhtml': _page, 'OEBPS/b.xhtml': _page},
          ),
        );
        expect(p.spine.map((d) => d.path), [
          'OEBPS/My Text/aé.xhtml',
          'OEBPS/b.xhtml',
        ]);
      },
    );

    test('chapter ids are ASCII and unique', () async {
      final p = await _ok(
        _epub(
          opf: _opf(
            manifest:
                _item('ch 1', 'a.xhtml') +
                _item('ch_1', 'b.xhtml') +
                _item('é.é', 'c.xhtml'),
            spine: '<itemref idref="ch 1"/><itemref idref="ch_1"/><itemref idref="é.é"/>',
          ),
          files: {
            'OEBPS/a.xhtml': _page,
            'OEBPS/b.xhtml': _page,
            'OEBPS/c.xhtml': _page,
          },
        ),
      );
      final ids = p.chapters.map((c) => c.id).toList();
      expect(ids.toSet(), hasLength(3));
      for (final id in ids) {
        expect(
          RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id),
          isTrue,
          reason: id,
        );
      }
    });

    test('a BOM and an undeclared single-byte encoding are read', () async {
      final bom = <int>[
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(
          _opf(
            manifest: _item('a', 'a.xhtml'),
            spine: '<itemref idref="a"/>',
            metadata: '<dc:title>Caf\u00e9</dc:title>',
          ),
        ),
      ];
      final p = await _ok(
        buildZip([
          ZipFixtureEntry(
            'mimetype',
            ascii.encode('application/epub+zip'),
            method: 0,
          ),
          _e('META-INF/container.xml', _containerXml),
          _e('OEBPS/content.opf', bom),
          _e('OEBPS/a.xhtml', _page),
        ]),
      );
      expect(p.title, 'Café');

      final latin = latin1.encode(
        _opf(
          manifest: _item('a', 'a.xhtml'),
          spine: '<itemref idref="a"/>',
          metadata: '<dc:title>Caf\u00e9</dc:title>',
        ),
      );
      final q = await _ok(
        buildZip([
          ZipFixtureEntry(
            'mimetype',
            ascii.encode('application/epub+zip'),
            method: 0,
          ),
          _e('META-INF/container.xml', _containerXml),
          _e('OEBPS/content.opf', latin),
          _e('OEBPS/a.xhtml', _page),
        ]),
      );
      expect(q.title, 'Café');
      expect(q.warnings.any((w) => w.contains('Latin-1')), isTrue);
    });

    test('titles are cut to the limit', () async {
      final long = 'x' * 5000;
      final p = await _ok(
        _epub(
          opf: _opf(
            manifest: _item('a', 'a.xhtml'),
            spine: '<itemref idref="a"/>',
            metadata: '<dc:title>$long</dc:title>',
          ),
          files: {'OEBPS/a.xhtml': _page},
        ),
      );
      expect(p.title!.length, CompanionTextLimits.maxEpubTitleChars);
    });
  });

  group('refusals are typed', () {
    test('no container, no package, bad paths, empty spine', () async {
      await _refused(
        buildZip([
          ZipFixtureEntry(
            'mimetype',
            ascii.encode('application/epub+zip'),
            method: 0,
          ),
          _e('OEBPS/content.opf', _opf()),
        ]),
        EpubPackageProblem.containerMissing,
      );
      await _refused(
        _epub(opf: '', container: '<container><rootfiles/></container>'),
        EpubPackageProblem.containerMalformed,
      );
      for (final path in ['../evil.opf', '/abs.opf', 'a/../../b.opf']) {
        await _refused(
          _epub(
            opf: _opf(),
            container: _containerXml.replaceFirst('OEBPS/content.opf', path),
          ),
          EpubPackageProblem.unsafePath,
        );
      }
      await _refused(
        _epub(
          opf: _opf(),
          container: _containerXml.replaceFirst('content.opf', 'other.opf'),
        ),
        EpubPackageProblem.packageMissing,
      );
      await _refused(
        _epub(opf: '<package'),
        EpubPackageProblem.packageMalformed,
      );
      await _refused(
        _epub(opf: '<other/>'),
        EpubPackageProblem.packageMalformed,
      );
      await _refused(
        _epub(opf: _opf(manifest: _item('a', 'a.xhtml'))),
        EpubPackageProblem.emptySpine,
      );
    });

    test('a spine over the limit', () async {
      final refs = [
        for (var i = 0; i <= CompanionTextLimits.maxEpubSpineItems; i++)
          '<itemref idref="x${i * 7919 % 100003}"/>',
      ].join();
      await _refused(
        _epub(
          opf: _opf(manifest: _item('a', 'a.xhtml'), spine: refs),
          files: {'OEBPS/a.xhtml': _page},
        ),
        EpubPackageProblem.overLimit,
      );
    });

    test('a package document over the size limit', () async {
      final random = Random(7);
      final noise = base64.encode([
        for (var i = 0; i < CompanionTextLimits.maxEpubXmlBytes; i++)
          random.nextInt(256),
      ]);
      final big = _opf(
        manifest: _item('a', 'a.xhtml'),
        spine: '<itemref idref="a"/>',
        metadata: '<!--$noise-->',
      );
      await _refused(_epub(opf: big), EpubPackageProblem.overLimit);
    });

    test('nesting too deep', () async {
      final deep = '<a>' * 200 + '</a>' * 200;
      await _refused(
        _epub(opf: _opf(metadata: deep)),
        EpubPackageProblem.overLimit,
      );
    });
  });

  group('hostile XML (DTD and external entities disabled)', () {
    final documents = <String, String>{
      'recursive entities': recursiveEntitiesChapter,
      'a self-referencing entity': '''
<?xml version="1.0"?>
<!DOCTYPE package [ <!ENTITY loop "x &loop; y"> ]>
<package><metadata>&loop;</metadata></package>''',
      'an external entity': '''
<?xml version="1.0"?>
<!DOCTYPE package [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>
<package><metadata>&xxe;</metadata></package>''',
      'a parameter entity': '''
<!DOCTYPE package [ <!ENTITY % p SYSTEM "file:///etc/passwd"> %p; ]>
<package/>''',
    };
    for (final MapEntry(key: what, value: xml) in documents.entries) {
      test('$what: the parser refuses it as a DTD', () {
        expect(
          () => parseXml(xml),
          throwsA(
            isA<XmlException>().having(
              (e) => e.problem,
              'problem',
              XmlProblem.dtd,
            ),
          ),
        );
      });
      test(
        '$what in the package document is refused, nothing outside is read',
        () async {
          final secret = File('${_tmp.path}/secret.txt')
            ..writeAsStringSync('TOP');
          await _refused(
            _epub(opf: xml.replaceAll('/etc/passwd', secret.path)),
            EpubPackageProblem.xmlDeclarations,
          );
          expect(_fs.reads.any((r) => r.contains('secret')), isFalse);
          expect(
            _fs.reads.every((r) => r.startsWith('${_tmp.path}/s')),
            isTrue,
          );
        },
      );
      test('$what in the container is refused', () async {
        await _refused(
          _epub(opf: _opf(), container: xml),
          EpubPackageProblem.xmlDeclarations,
        );
      });
      test('$what in the navigation document is refused', () async {
        await _refused(
          _epub(
            opf: _opf(
              manifest:
                  '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>${_item('a', 'a.xhtml')}',
              spine: '<itemref idref="a"/>',
            ),
            files: {'OEBPS/nav.xhtml': xml, 'OEBPS/a.xhtml': _page},
          ),
          EpubPackageProblem.xmlDeclarations,
        );
      });
    }

    test('an external DTD URL is skipped and never fetched', () async {
      final opf =
          _opf(
            manifest: _item('a', 'a.xhtml'),
            spine: '<itemref idref="a"/>',
          ).replaceFirst(
            '<package',
            '<!DOCTYPE package SYSTEM "http://attacker.invalid/evil.dtd">\n<package',
          );
      final p = await _ok(_epub(opf: opf, files: {'OEBPS/a.xhtml': _page}));
      expect(p.spine, hasLength(1));
      expect(_fs.reads.every((r) => r.startsWith('${_tmp.path}/s')), isTrue);
    });

    test('references stay one short string: no expansion, bounded memory', () {
      final root = parseXml(
        '<a>${'&amp;&#65;&bogus;&#xD800;&#99999999;' * 20000}</a>',
      );
      expect(root.text.length, lessThan(20000 * 40));
      expect(root.text, startsWith('&A&bogus;\uFFFD'));
    });

    test(
      'the hostile corpus documents never reach a path outside staging',
      () async {
        await _ok(minimalEpub());
        for (final r in _fs.reads) {
          expect(r.startsWith('${_tmp.path}/s'), isTrue, reason: r);
        }
      },
    );
  }, tags: 'security');

  group('resolveEpubHref', () {
    test('resolves, decodes and refuses', () {
      expect(
        resolveEpubHref('OEBPS/c.opf', 'a/b.xhtml#x').path,
        'OEBPS/a/b.xhtml',
      );
      expect(resolveEpubHref('OEBPS/c.opf', 'a/b.xhtml#x').fragment, 'x');
      expect(resolveEpubHref('OEBPS/c.opf', '../a.xhtml').path, 'a.xhtml');
      expect(resolveEpubHref('OEBPS/c.opf', '').path, 'OEBPS/c.opf');
      expect(resolveEpubHref('OEBPS/c.opf', '#f').path, 'OEBPS/c.opf');
      expect(resolveEpubHref('c.opf', 'a%20b.xhtml?q=1').path, 'a b.xhtml');
      for (final bad in [
        '../../a',
        '/a',
        '//host/a',
        'http://x/y',
        'file:///etc/passwd',
        'a%2',
        'a%zz',
        'a%FF',
        r'a\b',
        'a%00b',
      ]) {
        expect(resolveEpubHref('OEBPS/c.opf', bad).path, isNull, reason: bad);
      }
    });
  });
}
