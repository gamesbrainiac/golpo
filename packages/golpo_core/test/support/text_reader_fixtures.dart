/// Sample EPUB (2 and 3), MOBI and TXT files for the `text-reader` tasks
/// (add-companion-texts 2.2 to 2.24), built in memory so no binary file is
/// committed. All text was written for Golpo; none is taken from a book and
/// none is DRM-protected. The files the README next to the TXT samples
/// describes are in `fixtures/text_reader/`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'zip_fixtures.dart';

const _container = '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>
''';

String _xhtml(String title, String body, {String head = ''}) =>
    '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>$title</title>$head</head>
<body>$body</body>
</html>
''';

/// A tiny 1x1 PNG used as the illustration of the sample EPUBs (a real,
/// decodable one: the image extractor of task 2.5 decodes it).
final Uint8List tinyPng = Uint8List.fromList(
  img.encodePng(img.Image(width: 1, height: 1)..clear(img.ColorRgb8(9, 9, 9))),
);

ZipFixtureEntry _stored(String name, String text) =>
    ZipFixtureEntry(name, utf8.encode(text));

ZipFixtureEntry _mimetype() => ZipFixtureEntry(
  'mimetype',
  ascii.encode('application/epub+zip'),
  method: 0,
);

/// An EPUB 3 of three chapters in spine order (a Gutenberg-style book): a
/// navigation document, headings, paragraphs, italics, an inline illustration
/// with alternative text "A lighthouse", and a footnote reference.
Uint8List sampleEpub3() => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-sample-epub3</dc:identifier>
    <dc:title>Harbour Lights</dc:title><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/>
    <item id="c3" href="c3.xhtml" media-type="application/xhtml+xml"/>
    <item id="img" href="lighthouse.png" media-type="image/png"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/><itemref idref="c3"/></spine>
</package>
'''),
  _stored(
    'OEBPS/nav.xhtml',
    _xhtml(
      'Contents',
      '<nav epub:type="toc"><ol>'
          '<li><a href="c1.xhtml">The Harbour</a></li>'
          '<li><a href="c2.xhtml">The Lamp</a></li>'
          '<li><a href="c3.xhtml">The Letter</a></li></ol></nav>',
    ),
  ),
  _stored(
    'OEBPS/c1.xhtml',
    _xhtml(
      'The Harbour',
      '<h1>The Harbour</h1><p>The boats came in at <i>dusk</i>.</p>'
          '<p>A note<a href="c3.xhtml#n1" epub:type="noteref">1</a> follows.</p>',
    ),
  ),
  _stored(
    'OEBPS/c2.xhtml',
    _xhtml(
      'The Lamp',
      '<h1>The Lamp</h1><h2>Evening</h2><p>The keeper climbed the stair.</p>'
          '<p><img src="lighthouse.png" alt="A lighthouse"/></p>',
    ),
  ),
  _stored(
    'OEBPS/c3.xhtml',
    _xhtml(
      'The Letter',
      '<h1>The Letter</h1><p>It arrived by the morning boat.</p>'
          '<p id="n1">Note: written for Golpo tests.</p>',
    ),
  ),
  ZipFixtureEntry('OEBPS/lighthouse.png', tinyPng, method: 0),
]);

/// An EPUB 2 of two chapters with an NCX table of contents and no navigation
/// document.
Uint8List sampleEpub2() => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-sample-epub2</dc:identifier>
    <dc:title>Old Style</dc:title><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx"><itemref idref="c1"/><itemref idref="c2"/></spine>
</package>
'''),
  _stored('OEBPS/toc.ncx', '''
<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head/><docTitle><text>Old Style</text></docTitle>
  <navMap>
    <navPoint id="p1" playOrder="1"><navLabel><text>First</text></navLabel><content src="c1.xhtml"/></navPoint>
    <navPoint id="p2" playOrder="2"><navLabel><text>Second</text></navLabel><content src="c2.xhtml"/></navPoint>
  </navMap>
</ncx>
'''),
  _stored(
    'OEBPS/c1.xhtml',
    _xhtml('First', '<h1>First</h1><p>The first chapter.</p>'),
  ),
  _stored(
    'OEBPS/c2.xhtml',
    _xhtml('Second', '<h1>Second</h1><p>The second chapter.</p>'),
  ),
]);

/// An EPUB 3 of three spine documents with neither a navigation document nor
/// an NCX: the table of contents must come from the spine. The first two
/// chapters start with a heading, the third has only a `title`, and a fourth
/// document (a footnote page) is `linear="no"`.
Uint8List epubWithoutNavigation() => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-no-nav</dc:identifier>
    <dc:title>Unmarked</dc:title><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
    <item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/>
    <item id="c3" href="c3.xhtml" media-type="application/xhtml+xml"/>
    <item id="notes" href="notes.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/><itemref idref="c2"/><itemref idref="c3"/><itemref idref="notes" linear="no"/></spine>
</package>
'''),
  _stored('OEBPS/c1.xhtml', _xhtml('One', '<h1>The Harbour</h1><p>Text.</p>')),
  _stored(
    'OEBPS/c2.xhtml',
    _xhtml('Two', '<h2>The <i>Lamp</i></h2><p>Text.</p>'),
  ),
  _stored('OEBPS/c3.xhtml', _xhtml('The Letter', '<p>Only a paragraph.</p>')),
  _stored('OEBPS/notes.xhtml', _xhtml('Notes', '<p>A note.</p>')),
]);

/// An EPUB 3 with [entries] navigation entries, one spine item each.
Uint8List epubWithNavEntries(int entries) => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-nav-$entries</dc:identifier>
    <dc:title>Many Chapters</dc:title><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    ${[for (var i = 1; i <= entries; i++) '<item id="c$i" href="c$i.xhtml" media-type="application/xhtml+xml"/>'].join()}
  </manifest>
  <spine>${[for (var i = 1; i <= entries; i++) '<itemref idref="c$i"/>'].join()}</spine>
</package>
'''),
  _stored(
    'OEBPS/nav.xhtml',
    _xhtml(
      'Contents',
      '<nav epub:type="toc"><ol>${[for (var i = 1; i <= entries; i++) '<li><a href="c$i.xhtml">Chapter $i</a></li>'].join()}</ol></nav>',
    ),
  ),
  for (var i = 1; i <= entries; i++)
    _stored(
      'OEBPS/c$i.xhtml',
      _xhtml('Chapter $i', '<h1>Chapter $i</h1><p>Text of chapter $i.</p>'),
    ),
]);

/// An EPUB 3 declaring `rendition:layout` pre-paginated, with two pages that
/// each hold text and an image.
Uint8List fixedLayoutEpub() => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-fixed</dc:identifier>
    <dc:title>Fixed Pages</dc:title><dc:language>en</dc:language>
    <meta property="rendition:layout">pre-paginated</meta>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
    <item id="p2" href="p2.xhtml" media-type="application/xhtml+xml"/>
    <item id="img" href="art.png" media-type="image/png"/>
  </manifest>
  <spine><itemref idref="p1"/><itemref idref="p2"/></spine>
</package>
'''),
  _stored(
    'OEBPS/nav.xhtml',
    _xhtml(
      'Contents',
      '<nav epub:type="toc"><ol><li><a href="p1.xhtml">Page one</a></li></ol></nav>',
    ),
  ),
  _stored(
    'OEBPS/p1.xhtml',
    _xhtml(
      'Page one',
      '<div style="position:absolute;left:10px;top:10px"><p>Words on the first page.</p><img src="art.png" alt="Page art"/></div>',
      head: '<meta name="viewport" content="width=600, height=800"/>',
    ),
  ),
  _stored(
    'OEBPS/p2.xhtml',
    _xhtml(
      'Page two',
      '<div style="position:absolute;left:10px;top:10px"><p>Words on the second page.</p></div>',
      head: '<meta name="viewport" content="width=600, height=800"/>',
    ),
  ),
  ZipFixtureEntry('OEBPS/art.png', tinyPng, method: 0),
]);

/// An EPUB 3 whose single chapter is styled with CSS floats and absolute
/// positioning.
Uint8List floatingStylesEpub() => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-floats</dc:identifier>
    <dc:title>Floats</dc:title><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
    <item id="css" href="style.css" media-type="text/css"/>
  </manifest>
  <spine><itemref idref="c1"/></spine>
</package>
'''),
  _stored(
    'OEBPS/nav.xhtml',
    _xhtml(
      'Contents',
      '<nav epub:type="toc"><ol><li><a href="c1.xhtml">One</a></li></ol></nav>',
    ),
  ),
  _stored(
    'OEBPS/c1.xhtml',
    _xhtml(
      'One',
      '<h1>One</h1><p class="side">A floated aside.</p><p class="abs">An absolute paragraph.</p><p>Ordinary text.</p>',
      head: '<link rel="stylesheet" href="style.css"/>',
    ),
  ),
  _stored(
    'OEBPS/style.css',
    '.side { float: right; width: 30%; } .abs { position: absolute; top: 4px; left: 4px; }',
  ),
]);

/// An EPUB 3 whose chapter holds a script element, an `onclick` handler and a
/// remote image, around visible text.
Uint8List scriptedEpub() => buildZip([
  _mimetype(),
  _stored('META-INF/container.xml', _container),
  _stored('OEBPS/content.opf', '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-scripted</dc:identifier>
    <dc:title>Scripted</dc:title><dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/></spine>
</package>
'''),
  _stored(
    'OEBPS/nav.xhtml',
    _xhtml(
      'Contents',
      '<nav epub:type="toc"><ol><li><a href="c1.xhtml">One</a></li></ol></nav>',
    ),
  ),
  _stored(
    'OEBPS/c1.xhtml',
    _xhtml(
      'One',
      '<h1>One</h1><p onclick="steal()">Visible text stays.</p>'
          '<script>steal();</script>'
          '<p><img src="https://tracker.example/pixel.gif" alt=""/></p>'
          '<p><a href="https://example.org/page">An outside page</a></p>',
    ),
  ),
]);

/// The MOBI compression value of PalmDOC (1 is none, 2 is PalmDOC, 17480 is
/// HUFF/CDIC); [unsupportedMobiCompression] is none of them.
const unsupportedMobiCompression = 99;

/// A minimal non-DRM MOBI 6 file: a PalmDB header, one record holding the
/// PalmDOC and MOBI headers, and one uncompressed text record. [compression]
/// is the value written in the PalmDOC header.
Uint8List sampleMobi({
  String html =
      '<html><body><h1>Chapter One</h1><p>The first <i>chapter</i> of a '
      'tiny novel.</p><mbp:pagebreak/><h1>Chapter Two</h1><p>The second '
      'chapter.</p></body></html>',
  int compression = 1,
  String title = 'Tiny Novel',
}) {
  final text = utf8.encode(html);
  final titleBytes = utf8.encode(title);
  const mobiHeaderLength = 232;
  // Record 0: PalmDOC header (16) + MOBI header (232) + title.
  final rec0 = ByteData(16 + mobiHeaderLength + titleBytes.length + 2);
  rec0.setUint16(0, compression);
  rec0.setUint32(4, text.length);
  rec0.setUint16(8, 1); // text record count
  rec0.setUint16(10, 4096); // record size
  rec0.setUint16(12, 0); // encryption: none
  for (var i = 0; i < 4; i++) {
    rec0.setUint8(16 + i, 'MOBI'.codeUnitAt(i));
  }
  rec0.setUint32(20, mobiHeaderLength);
  rec0.setUint32(24, 2); // MOBI type: book
  rec0.setUint32(28, 65001); // UTF-8
  rec0.setUint32(36, 6); // MOBI version
  rec0.setUint32(84, 16 + mobiHeaderLength); // full name offset
  rec0.setUint32(88, titleBytes.length);
  final record0 = rec0.buffer.asUint8List();
  record0.setRange(
    16 + mobiHeaderLength,
    16 + mobiHeaderLength + titleBytes.length,
    titleBytes,
  );

  const records = 2;
  const listEnd = 78 + records * 8 + 2;
  final out = BytesBuilder();
  final header = ByteData(listEnd);
  for (var i = 0; i < title.length && i < 31; i++) {
    header.setUint8(i, title.codeUnitAt(i));
  }
  for (var i = 0; i < 8; i++) {
    header.setUint8(60 + i, 'BOOKMOBI'.codeUnitAt(i));
  }
  header.setUint16(76, records);
  header.setUint32(78, listEnd);
  header.setUint32(78 + 8, listEnd + record0.length);
  header.setUint8(78 + 8 + 4, 0);
  out
    ..add(header.buffer.asUint8List())
    ..add(record0)
    ..add(text);
  return out.toBytes();
}

/// A TXT of [chapters] chapters headed "CHAPTER I." and so on, each of two
/// short paragraphs, wrapped at 72 columns.
String chapterHeadingsTxt({int chapters = 27}) {
  final b = StringBuffer('A Tiny Serial\n\n');
  for (var i = 1; i <= chapters; i++) {
    b
      ..writeln('CHAPTER ${_roman(i)}.\n')
      ..writeln(
        _wrap72(
          'The lamp was lit on night $i and the harbour was quiet. '
          'Nobody came by the road, and the keeper wrote down the weather.',
        ),
      )
      ..writeln()
      ..writeln(
        _wrap72(
          'On the next morning the boats went out again, as '
          'they always had, and the tide took the last of the fog.',
        ),
      )
      ..writeln();
  }
  return b.toString();
}

/// A TXT of two paragraphs wrapped at 72 columns, with no headings.
String hardWrappedTxt() =>
    '${_wrap72('This paragraph was wrapped by an old tool at seventy-two '
    'columns, so every line break inside it is only an artefact of the '
    'width and the reader must join the lines again before showing it.')}\n\n'
    '${_wrap72('A second paragraph follows after a blank line and is wrapped '
    'in the same way, so that most lines share one fixed width.')}\n';

/// A TXT of a few loose paragraphs and no recognisable heading.
String noHeadingsTxt() =>
    'The sea was calm that day.\n\nA gull sat on the post and said nothing.\n\n'
    'Then the wind rose a little, and that was all.\n';

String _wrap72(String text) {
  final lines = <String>[];
  var line = '';
  for (final word in text.split(' ')) {
    if (line.isNotEmpty && line.length + 1 + word.length > 72) {
      lines.add(line);
      line = word;
    } else {
      line = line.isEmpty ? word : '$line $word';
    }
  }
  if (line.isNotEmpty) lines.add(line);
  return lines.join('\n');
}

String _roman(int n) {
  const table = [
    (1000, 'M'),
    (900, 'CM'),
    (500, 'D'),
    (400, 'CD'),
    (100, 'C'),
    (90, 'XC'),
    (50, 'L'),
    (40, 'XL'),
    (10, 'X'),
    (9, 'IX'),
    (5, 'V'),
    (4, 'IV'),
    (1, 'I'),
  ];
  var rest = n;
  final b = StringBuffer();
  for (final (value, glyph) in table) {
    while (rest >= value) {
      b.write(glyph);
      rest -= value;
    }
  }
  return b.toString();
}
