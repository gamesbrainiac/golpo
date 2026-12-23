/// Chapter boundaries from the table of contents (add-companion-texts task
/// 2.31): a content document holding several contents targets is cut into
/// chapters, links follow their anchors, and a heading-less document after a
/// cut one continues it.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/epub_convert_support.dart';
import '../support/zip_fixtures.dart';

const _container =
    '<?xml version="1.0"?><container version="1.0" '
    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
    '<rootfile full-path="OEBPS/content.opf" '
    'media-type="application/oebps-package+xml"/></rootfiles></container>';

/// An EPUB 3 with the content documents [docs] (id to body markup) in spine
/// order and a navigation document listing [nav] (href to title; a list
/// value nests its entries one level down).
Uint8List _epub(Map<String, String> docs, List<(String, String)> nav) {
  String page(String body) =>
      '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>Same title'
      '</title></head><body>$body</body></html>';
  final items = [
    for (final id in docs.keys)
      '<item id="$id" href="$id.xhtml" media-type="application/xhtml+xml"/>',
  ].join();
  final spine = [for (final id in docs.keys) '<itemref idref="$id"/>'].join();
  final entries = [
    for (final (href, title) in nav) '<li><a href="$href">$title</a></li>',
  ].join();
  return buildZip([
    ZipFixtureEntry(
      'mimetype',
      ascii.encode('application/epub+zip'),
      method: 0,
    ),
    ZipFixtureEntry('META-INF/container.xml', utf8.encode(_container)),
    ZipFixtureEntry(
      'OEBPS/content.opf',
      utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
        'unique-identifier="id"><metadata '
        'xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">'
        'golpo-split</dc:identifier><dc:title>Split</dc:title></metadata>'
        '<manifest><item id="nav" href="nav.xhtml" '
        'media-type="application/xhtml+xml" properties="nav"/>$items'
        '</manifest><spine>$spine</spine></package>',
      ),
    ),
    ZipFixtureEntry(
      'OEBPS/nav.xhtml',
      utf8.encode(
        '<html xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:epub="http://www.idpf.org/2007/ops"><body>'
        '<nav epub:type="toc"><ol>$entries</ol></nav></body></html>',
      ),
    ),
    for (final MapEntry(key: id, value: body) in docs.entries)
      ZipFixtureEntry('OEBPS/$id.xhtml', utf8.encode(page(body))),
  ]);
}

Future<List<TextChapter>> _chapters(Uint8List epub) async =>
    convertedChapters(await convertEpubBytes(epub));

List<String> _titles(List<TextChapter> c) => [for (final x in c) x.title];

String _text(TextChapter c) => [for (final b in c.blocks) b.plainText].join();

void main() {
  test('stories inside one document become chapters titled by the '
      'contents', () async {
    final chapters = await _chapters(
      _epub(
        {
          'body':
              '<h1>The Header of the File</h1><p>Licence words.</p>'
              '<h2 id="a">ONE</h2><p>First story.</p>'
              '<h3 id="b">ONE—II</h3><p>Its second part.</p>'
              '<h2 id="c">TWO</h2><p>Second story.</p>',
        },
        [
          ('body.xhtml#a', 'ONE'),
          ('body.xhtml#b', 'ONE—II'),
          ('body.xhtml#c', 'TWO'),
        ],
      ),
    );
    expect(_titles(chapters), [
      'The Header of the File',
      'ONE',
      'ONE—II',
      'TWO',
    ]);
    expect(_text(chapters[2]), 'ONE—IIIts second part.');
    expect({for (final c in chapters) c.id}, hasLength(4));
  });

  test('a start without a heading opens the first chapter', () async {
    final chapters = await _chapters(
      _epub(
        {
          'body':
              '<p>Page art.</p><h2 id="a">ONE</h2><p>First.</p>'
              '<h2 id="b">TWO</h2><p>Second.</p>',
        },
        [('body.xhtml#a', 'ONE'), ('body.xhtml#b', 'TWO')],
      ),
    );
    expect(_titles(chapters), ['ONE', 'TWO']);
    expect(_text(chapters.first), startsWith('Page art.'));
  });

  test('links and notes follow their anchor into the new chapter', () async {
    final chapters = await _chapters(
      _epub(
        {
          'front':
              '<h1>Front</h1><p><a href="body.xhtml#c">to two</a> '
              '<a href="body.xhtml">to the file</a></p>',
          'body':
              '<h2 id="a">ONE</h2><p>First.</p>'
              '<h2 id="c">TWO</h2><p id="p2">Second.</p>',
        },
        [
          ('front.xhtml', 'Front'),
          ('body.xhtml#a', 'ONE'),
          ('body.xhtml#c', 'TWO'),
        ],
      ),
    );
    expect(_titles(chapters), ['Front', 'ONE', 'TWO']);
    final links = [
      for (final s in (chapters.first.blocks[1] as ParagraphBlock).spans)
        if (s is LinkSpan) s.target,
    ];
    expect(links, [
      InternalLinkTarget(chapters[2].id, 'c'),
      InternalLinkTarget(chapters[1].id),
    ]);
    final index = TextAnchorIndex.build(chapters);
    expect(
      index.resolve(chapters[2].id, 'c'),
      const TextLocation(chapterIndex: 2),
    );
  });

  test('a document without entry or heading after a cut one continues '
      'it', () async {
    final chapters = await _chapters(
      _epub(
        {
          'one': '<h2 id="a">ONE</h2><p>First.</p><h2 id="b">TABLES</h2>',
          'two': '<p>More tables.</p>',
          'three': '<h2>Licence</h2><p>Terms.</p>',
        },
        [
          ('one.xhtml#a', 'ONE'),
          ('one.xhtml#b', 'TABLES'),
          ('three.xhtml', 'Licence'),
        ],
      ),
    );
    expect(_titles(chapters), ['ONE', 'TABLES', 'Licence']);
    expect(_text(chapters[1]), 'TABLESMore tables.');
  });

  test('without cuts each document stays one chapter', () async {
    final chapters = await _chapters(
      _epub(
        {'p1': '<p>Page one.</p>', 'p2': '<p>Page two.</p>'},
        [('p1.xhtml', 'Pages')],
      ),
    );
    expect(chapters, hasLength(2));
  });

  test('a part number after a dash is read as a number', () {
    final t = normaliseChapterTitle('CINDERELLA—II');
    expect(t.nameTokens, ['cinderella']);
    expect(t.ordinals.single.value, 2);
    expect(normaliseChapterTitle('If Ever I See').ordinals, isEmpty);
    expect(
      alignChapters(
        ['If Ever I See', 'An Indian Story'],
        ['AN INDIAN STORY—I', 'AN INDIAN STORY—II'],
      ).pairFor(0),
      isNull,
    );
  });
}
