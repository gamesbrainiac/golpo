/// EPUB cases of the text format fuzz test: a valid book built in code
/// (container, package document, navigation document or NCX, content
/// documents, style sheet, images) and mutated by structure: zip entries,
/// package and navigation documents, XHTML, CSS and images (add-companion-
/// texts task 2.21; design D3, D4, D15; spec "Archive safety for EPUB files").
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;

import '../support/zip_fixtures.dart';
import 'text_fuzz_common.dart';

/// One archive entry of the model (mutable twin of [ZipFixtureEntry]).
class EEntry {
  EEntry(this.name, List<int> data, {this.method = 8})
    : data = Uint8List.fromList(data);

  /// A `String` or the raw name bytes.
  Object name;
  Uint8List data;
  int method;
  int flags = 0;
  int? declaredSize;
  bool corrupt = false;
  String? localName;
  int externalAttributes = 0;
  int versionMadeBy = 20;
  bool symlink = false;

  String get path => name is String ? name as String : '';
  String get text => utf8.decode(data, allowMalformed: true);
  set text(String s) => data = Uint8List.fromList(utf8.encode(s));

  ZipFixtureEntry toZip() => symlink
      ? ZipFixtureEntry.symlink(path, text)
      : ZipFixtureEntry(
          name,
          data,
          method: method,
          flags: flags,
          declaredSize: declaredSize,
          corruptData: corrupt,
          localName: localName,
          externalAttributes: externalAttributes,
          versionMadeBy: versionMadeBy,
        );
}

/// The mutable model of a book.
class EpubBook {
  final List<EEntry> entries = [];
  int chapters = 1;
  bool hasNav = true;
  bool hasNcx = false;
  int images = 0;

  EEntry? byPath(String path) {
    for (final e in entries) {
      if (e.path == path) return e;
    }
    return null;
  }

  EEntry get opf =>
      byPath('OEBPS/content.opf') ?? EEntry('OEBPS/content.opf', const []);
  EEntry get container =>
      byPath('META-INF/container.xml') ??
      EEntry('META-INF/container.xml', const []);

  List<EEntry> get chapterEntries => [
    for (final e in entries)
      if (RegExp(r'^OEBPS/ch\d+\.xhtml$').hasMatch(e.path)) e,
  ];

  Uint8List build() => buildZip([for (final e in entries) e.toZip()]);
}

const _containerXml =
    '<?xml version="1.0"?><container version="1.0" '
    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
    '<rootfile full-path="OEBPS/content.opf" '
    'media-type="application/oebps-package+xml"/></rootfiles></container>';

Uint8List _png(Rng r, {int? w, int? h}) {
  final image = img.Image(
    width: w ?? r.range(1, 16),
    height: h ?? r.range(1, 16),
    numChannels: 3,
  )..clear(img.ColorRgb8(r.n(256), r.n(256), r.n(256)));
  return img.encodePng(image);
}

String _chapter(Rng r, int i, int n, int images) {
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n');
  if (r.chance(0.3)) b.write('<!DOCTYPE html>\n');
  b.write(
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">'
    '<head><title>Chapter $i</title>'
    '<link rel="stylesheet" type="text/css" href="style.css"/></head><body>',
  );
  b.write('<h1 id="top$i">Chapter $i</h1>');
  for (var p = 0; p < r.range(2, 8); p++) {
    b.write(
      '<p${r.chance(0.3) ? ' class="c"' : ''} id="p$i-$p">${r.sentence(r.range(8, 50))} '
      '<em>${r.sentence(2)}</em> &amp; <b>${r.sentence(2)}</b> &#x2014; caf\u00e9.</p>',
    );
  }
  if (i < n) {
    b.write(
      '<p><a href="ch${i + 1}.xhtml#top${i + 1}">${r.sentence(2)}</a></p>',
    );
  }
  if (r.chance(0.3)) {
    b.write(
      '<p>Note<a epub:type="noteref" href="#fn$i">1</a></p>'
      '<aside epub:type="footnote" id="fn$i"><p>${r.sentence(5)}</p></aside>',
    );
  }
  if (r.chance(0.3)) {
    b.write('<ul><li>${r.sentence(3)}</li><li>${r.sentence(3)}</li></ul>');
  }
  if (r.chance(0.2)) {
    b.write(
      '<table><tr><th>${r.sentence(1)}</th><td>${r.sentence(2)}</td></tr></table>',
    );
  }
  if (r.chance(0.2)) {
    b.write('<blockquote><p>${r.sentence(9)}</p></blockquote>');
  }
  if (r.chance(0.15)) {
    b.write('<pre>${r.sentence(4)}\n  ${r.sentence(3)}</pre>');
  }
  if (r.chance(0.15)) b.write('<hr/>');
  if (images > 0 && r.chance(0.6)) {
    b.write(
      '<p><img src="img/i${r.range(1, images)}.png" alt="${r.sentence(2)}"/></p>',
    );
  }
  b.write('</body></html>');
  return b.toString();
}

/// A valid book from [r].
EpubBook baseEpub(Rng r) {
  final b = EpubBook()
    ..chapters = r.range(1, 5)
    ..images = r.range(0, 2);
  b.hasNav = r.chance(0.7);
  b.hasNcx = !b.hasNav || r.chance(0.4);
  final n = b.chapters;
  b.entries.add(
    EEntry('mimetype', ascii.encode('application/epub+zip'), method: 0),
  );
  b.entries.add(EEntry('META-INF/container.xml', utf8.encode(_containerXml)));
  final items = StringBuffer();
  final spine = StringBuffer();
  if (b.hasNav) {
    items.write(
      '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
    );
  }
  if (b.hasNcx) {
    items.write(
      '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
    );
  }
  items.write('<item id="css" href="style.css" media-type="text/css"/>');
  for (var i = 1; i <= n; i++) {
    items.write(
      '<item id="ch$i" href="ch$i.xhtml" media-type="application/xhtml+xml"/>',
    );
    spine.write('<itemref idref="ch$i"/>');
  }
  for (var k = 1; k <= b.images; k++) {
    items.write('<item id="i$k" href="img/i$k.png" media-type="image/png"/>');
  }
  b.entries.add(
    EEntry(
      'OEBPS/content.opf',
      utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">'
        '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:identifier id="id">urn:uuid:fuzz-${r.n(1000000)}</dc:identifier>'
        '<dc:title>${r.sentence(3)}</dc:title><dc:language>en</dc:language>'
        '<dc:creator>${r.sentence(2)}</dc:creator></metadata>'
        '<manifest>$items</manifest>'
        '<spine${b.hasNcx ? ' toc="ncx"' : ''}>$spine</spine></package>',
      ),
    ),
  );
  if (b.hasNav) {
    final li = [
      for (var i = 1; i <= n; i++)
        '<li><a href="ch$i.xhtml">Chapter $i</a></li>',
    ].join();
    b.entries.add(
      EEntry(
        'OEBPS/nav.xhtml',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8"?><html xmlns="http://www.w3.org/1999/xhtml" '
          'xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head>'
          '<body><nav epub:type="toc"><ol>$li</ol></nav></body></html>',
        ),
      ),
    );
  }
  if (b.hasNcx) {
    final points = [
      for (var i = 1; i <= n; i++)
        '<navPoint id="np$i" playOrder="$i"><navLabel><text>Chapter $i</text></navLabel>'
            '<content src="ch$i.xhtml"/></navPoint>',
    ].join();
    b.entries.add(
      EEntry(
        'OEBPS/toc.ncx',
        utf8.encode(
          '<?xml version="1.0" encoding="UTF-8"?><ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" '
          'version="2005-1"><head/><docTitle><text>T</text></docTitle><navMap>$points</navMap></ncx>',
        ),
      ),
    );
  }
  b.entries.add(
    EEntry(
      'OEBPS/style.css',
      utf8.encode('p { margin: 0; } .c { font-style: italic; }'),
    ),
  );
  for (var i = 1; i <= n; i++) {
    b.entries.add(
      EEntry('OEBPS/ch$i.xhtml', utf8.encode(_chapter(r, i, n, b.images))),
    );
  }
  for (var k = 1; k <= b.images; k++) {
    b.entries.add(EEntry('OEBPS/img/i$k.png', _png(r), method: 0));
  }
  return b;
}

typedef _Mutator = Mut Function(Rng r, EpubBook b, FuzzCase c);

final List<(double, _Mutator)> _mutators = [
  // zip entries
  (2, _duplicateName),
  (2, _caseDuplicate),
  (3, _unsafeName),
  (2, _nestedArchive),
  (1, _symlink),
  (2, _corruptData),
  (2, _badMethod),
  (1, _encryptedFlag),
  (2, _ratioBomb),
  (2, _declaredLie),
  (1, _manyEntries),
  (3, _skippedExtras),
  (2, _archiveSignature),
  (2, _encryptionXml),
  (2, _mimetypeVariant),
  (1, _localNameMismatch),
  // package
  (2, _containerMissing),
  (3, _containerDamage),
  (2, _opfMissingParts),
  (3, _spineDamage),
  (2, _manifestFlood),
  (3, _hrefDamage),
  (2, _opfDepth),
  (2, _opfDoctype),
  (1, _opfHuge),
  (2, _opfAttributes),
  (3, _xmlEncoding),
  (3, _navDamage),
  (2, _chapterRemoved),
  // content documents
  (5, _injections),
  (3, _brokenNesting),
  (2, _hugeAttribute),
  (3, _entities),
  (2, _entityDefinitions),
  (2, _namespaces),
  (3, _deepNesting),
  (2, _manyElements),
  (2, _bigChapter),
  (3, _linkPatterns),
  (3, _limitStress),
  // css
  (3, _cssJunk),
  (1, _cssOversize),
  // images
  (3, _imageWrongType),
  (3, _imageSizeLie),
  (1, _manyImages),
  (2, _imageDamage),
  (1, _bigImage),
];

/// An EPUB case from [r].
FuzzCase epubCase(Rng r) {
  final b = baseEpub(r);
  final c = FuzzCase('epub', Uint8List(0), [], []);
  final count = r.pick([0, 1, 1, 1, 2, 3]);
  for (var i = 0; i < count; i++) {
    final weights = [for (final m in _mutators) m.$1];
    c.muts.add(_mutators[r.weighted(weights)].$2(r, b, c));
  }
  c.bytes = b.build();
  if (r.chance(0.1)) c.muts.add(eocdFields(r, c));
  if (r.chance(0.2)) c.muts.add(damageBytes(r, c));
  return c;
}

EEntry _any(Rng r, EpubBook b) =>
    r.pick(b.entries.where((e) => e.path != 'mimetype').toList());
EEntry _chapterOf(Rng r, EpubBook b) {
  final cs = b.chapterEntries;
  return cs.isEmpty ? _any(r, b) : r.pick(cs);
}

int _sentinelCounter = 0;
String _sentinel(FuzzCase c) {
  final s = 'zqsentinel${_sentinelCounter++}x';
  c.forbidden.add(s);
  return s;
}

const _unsafeOnly = {TextRefusal.unsafe};
const _corruptOnly = {TextRefusal.corrupt};
const _limits = {TextRefusal.archiveLimits};

// ------------------------------------------------------------ zip entries

Mut _duplicateName(Rng r, EpubBook b, FuzzCase c) {
  final e = _any(r, b);
  b.entries.insert(
    1 + r.n(b.entries.length),
    EEntry(e.name, e.data, method: e.method),
  );
  return const Mut('zip.duplicate-name', Cert.reject, _unsafeOnly);
}

Mut _caseDuplicate(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  b.entries.add(
    EEntry(e.path.toUpperCase().replaceFirst('OEBPS', 'oebps'), e.data),
  );
  return const Mut('zip.case-duplicate', Cert.reject, _unsafeOnly);
}

Mut _unsafeName(Rng r, EpubBook b, FuzzCase c) {
  final name = r.pick<Object>([
    '../evil.xhtml',
    'OEBPS/../../evil.xhtml',
    '/abs/evil.xhtml',
    'C:/evil.xhtml',
    'OEBPS\\evil.xhtml',
    'OEBPS/ev\u0001il.xhtml',
    'OEBPS/ev\u202Eil.xhtml',
    'OEBPS//double.xhtml',
    'OEBPS/./dot.xhtml',
    'OEBPS/trail. ',
    'OEBPS/${'a' * 300}.xhtml',
    'OEBPS/${List.filled(40, 'd').join('/')}/x.xhtml',
    [
      0x4F,
      0x45,
      0x42,
      0x50,
      0x53,
      0x2F,
      0xFF,
      0xFE,
      0x2E,
      0x78,
    ], // invalid UTF-8
    '\uFEFFOEBPS/bom.xhtml',
    'OEBPS/e\u0301.xhtml',
  ]);
  b.entries.add(EEntry(name, utf8.encode('<html/>')));
  return const Mut('zip.unsafe-name', Cert.reject, _unsafeOnly);
}

Mut _nestedArchive(Rng r, EpubBook b, FuzzCase c) {
  b.entries.add(
    EEntry(
      'OEBPS/${r.pick(['inner.zip', 'a.epub', 'b.7z', 'c.jar'])}',
      r.bytes(40),
      method: 0,
    ),
  );
  return const Mut('zip.nested-archive', Cert.reject, _unsafeOnly);
}

Mut _symlink(Rng r, EpubBook b, FuzzCase c) {
  final e = EEntry(
    'OEBPS/link.xhtml',
    utf8.encode(r.pick(['/etc/passwd', '../x', 'ch1.xhtml'])),
  )..symlink = true;
  b.entries.add(e);
  return const Mut('zip.symlink', Cert.reject, _unsafeOnly);
}

Mut _corruptData(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  if (e.data.length < 64) return const Mut('zip.corrupt-data', Cert.unknown);
  e.corrupt = true;
  return const Mut('zip.corrupt-data', Cert.reject, {
    TextRefusal.corrupt,
    TextRefusal.archiveLimits,
  });
}

Mut _badMethod(Rng r, EpubBook b, FuzzCase c) {
  _chapterOf(r, b).method = r.pick([1, 6, 9, 12, 14, 93, 99]);
  return const Mut('zip.bad-method', Cert.reject);
}

Mut _encryptedFlag(Rng r, EpubBook b, FuzzCase c) {
  _chapterOf(r, b).flags |= r.pick([1, 0x41]);
  return const Mut('zip.encrypted-flag', Cert.reject);
}

/// A style sheet of zeros that expands far past 200:1.
Mut _ratioBomb(Rng r, EpubBook b, FuzzCase c) {
  b.entries.add(
    EEntry('OEBPS/pad.css', Uint8List(r.range(1, 6) * 1024 * 1024)),
  );
  return const Mut('zip.ratio-bomb', Cert.reject, _limits);
}

Mut _declaredLie(Rng r, EpubBook b, FuzzCase c) {
  final e = _any(r, b);
  e.declaredSize = r.pick([
    60 * 1024 * 1024,
    0xFFFFFFFF,
    400 * 1024 * 1024,
    0x7FFFFFFF,
  ]);
  return const Mut('zip.declared-size-lie', Cert.reject);
}

Mut _manyEntries(Rng r, EpubBook b, FuzzCase c) {
  final n = r.pick([10001, 10050, 12000, 9000]);
  for (var i = 0; i < n; i++) {
    b.entries.add(EEntry('OEBPS/f/$i.txt', const [], method: 0));
  }
  return Mut(
    'zip.many-entries',
    n > 10000 ? Cert.reject : Cert.unknown,
    n > 10000 ? _limits : null,
  );
}

/// Files the guard skips without writing: nothing about the book changes.
Mut _skippedExtras(Rng r, EpubBook b, FuzzCase c) {
  final s = _sentinel(c);
  final extras = <(Object, List<int>)>[
    ('OEBPS/app.js', utf8.encode('alert("$s")')),
    ('OEBPS/font.ttf', r.bytes(300)),
    ('OEBPS/pic.svg', utf8.encode('<svg><script>$s</script></svg>')),
    ('__MACOSX/._ch1.xhtml', r.bytes(50)),
    ('OEBPS/.hidden', utf8.encode(s)),
    ('META-INF/other.xml', utf8.encode('<x>$s</x>')),
    ('OEBPS/movie.mp4', r.bytes(200)),
    ('OEBPS/run.exe', [0x4D, 0x5A, ...r.bytes(60)]),
    ('OEBPS/page.html.bak', utf8.encode(s)),
  ];
  extras.shuffle(r.r);
  for (final (name, data) in extras.take(r.range(1, 4))) {
    if (b.byPath(name as String) == null) b.entries.add(EEntry(name, data));
  }
  return const Mut('zip.skipped-extras', Cert.accept);
}

Mut _archiveSignature(Rng r, EpubBook b, FuzzCase c) {
  final sig = r.pick([
    [0x50, 0x4B, 0x03, 0x04],
    [0x1F, 0x8B, 0x08],
    [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C],
    [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07],
  ]);
  b.entries.add(EEntry('OEBPS/extra.xml', [...sig, ...r.bytes(30)]));
  return const Mut('zip.archive-signature', Cert.reject, _unsafeOnly);
}

Mut _encryptionXml(Rng r, EpubBook b, FuzzCase c) {
  final which = r.n(3);
  final uri = r.pick(['OEBPS/ch1.xhtml', 'OEBPS/style.css', 'x']);
  final xml = which == 0
      ? '<?xml version="1.0"?><encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" '
            'xmlns:enc="http://www.w3.org/2001/04/xmlenc#"><enc:EncryptedData>'
            '<enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/>'
            '<enc:CipherData><enc:CipherReference URI="$uri"/></enc:CipherData></enc:EncryptedData></encryption>'
      : which == 1
      ? 'not xml at all'
      : '<encryption>${'<a>' * 40}</encryption>';
  b.entries.add(EEntry('META-INF/encryption.xml', utf8.encode(xml)));
  return which == 0
      ? const Mut('zip.encryption-xml', Cert.reject, {TextRefusal.drmProtected})
      : const Mut('zip.encryption-xml-junk', Cert.reject);
}

Mut _mimetypeVariant(Rng r, EpubBook b, FuzzCase c) {
  final m = b.byPath('mimetype') ?? EEntry('mimetype', const []);
  switch (r.n(4)) {
    case 0:
      m.data = Uint8List.fromList(utf8.encode('application/epub+zip\n'));
    case 1:
      m.data = Uint8List.fromList(utf8.encode('application/zip'));
    case 2:
      b.entries.remove(m);
    default:
      b.entries.remove(m);
      b.entries.add(m);
  }
  return const Mut('zip.mimetype', Cert.unknown);
}

Mut _localNameMismatch(Rng r, EpubBook b, FuzzCase c) {
  _chapterOf(r, b).localName = r.pick([
    'OEBPS/other.xhtml',
    '../x',
    'ch1.xhtml',
  ]);
  return const Mut('zip.local-name', Cert.reject);
}

/// Patches the end-of-central-directory record of a finished archive.
Mut eocdFields(Rng r, FuzzCase c) {
  final b = c.bytes;
  for (var i = b.length - 22; i >= 0 && i > b.length - 70000; i--) {
    if (b[i] == 0x50 && b[i + 1] == 0x4B && b[i + 2] == 5 && b[i + 3] == 6) {
      switch (r.n(5)) {
        case 0:
          b.put16(i + 10, r.edge32());
        case 1:
          b.put32(i + 12, r.edge32());
        case 2:
          b.put32(i + 16, r.edge32());
        case 3:
          b.put16(i + 20, r.edge32());
        default:
          b.put16(i + 8, r.edge32());
      }
      return const Mut('zip.eocd-fields', Cert.unknown);
    }
  }
  return const Mut('zip.eocd-fields', Cert.unknown);
}

// ---------------------------------------------------------------- package

Mut _containerMissing(Rng r, EpubBook b, FuzzCase c) {
  b.entries.remove(b.container);
  return const Mut('package.container-missing', Cert.reject);
}

Mut _containerDamage(Rng r, EpubBook b, FuzzCase c) {
  final e = b.container;
  switch (r.n(8)) {
    case 0:
      e.text = '';
      return const Mut('package.container-empty', Cert.reject);
    case 1:
      e.text = 'garbage <<<';
      return const Mut('package.container-garbage', Cert.reject);
    case 2:
      e.text = e.text.replaceAll(
        'OEBPS/content.opf',
        r.pick([
          '../x.opf',
          '/etc/passwd',
          'OEBPS/missing.opf',
          '',
          'OEBPS/../../x.opf',
          'OEBPS/ch1.xhtml',
        ]),
      );
      return const Mut('package.container-path', Cert.reject);
    case 3:
      e.text = e.text.replaceAll(
        '<rootfiles>',
        '<rootfiles>${'<rootfile full-path="x.opf" media-type="application/x"/>' * r.range(1, 50)}',
      );
      return const Mut('package.container-many-rootfiles', Cert.unknown);
    case 4:
      e.text = e.text.replaceAll(
        '<rootfile ',
        '<rootfile ${'a${r.n(9)}="${'v' * 5000}" '}',
      );
      return const Mut('package.container-attrs', Cert.unknown);
    case 5:
      e.data = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...e.data]);
      return const Mut('package.container-bom', Cert.unknown);
    case 6:
      e.text = '<?xml version="1.0"?>${'<a>' * r.range(130, 400)}${e.text}';
      return const Mut('package.container-deep', Cert.reject);
    default:
      e.text = e.text.replaceFirst(
        '<?xml version="1.0"?>',
        '<?xml version="1.0"?><!-- ${'c' * r.range(10, 5000)} -->',
      );
      return const Mut('package.container-comment', Cert.unknown);
  }
}

Mut _opfMissingParts(Rng r, EpubBook b, FuzzCase c) {
  final e = b.opf;
  switch (r.n(5)) {
    case 0:
      e.text = e.text.replaceAll(RegExp('<manifest>.*</manifest>'), '');
      return const Mut('package.no-manifest', Cert.reject);
    case 1:
      e.text = e.text.replaceAll(RegExp('<spine.*</spine>'), '');
      return const Mut('package.no-spine', Cert.reject);
    case 2:
      e.text = e.text.replaceAll(RegExp('<itemref [^>]*/>'), '');
      return const Mut('package.empty-spine', Cert.reject);
    case 3:
      e.text = e.text.replaceAll(RegExp('<metadata.*</metadata>'), '');
      return const Mut('package.no-metadata', Cert.unknown);
    default:
      e.text = e.text.replaceAll('</package>', '');
      return const Mut('package.unclosed', Cert.reject);
  }
}

Mut _spineDamage(Rng r, EpubBook b, FuzzCase c) {
  final e = b.opf;
  switch (r.n(6)) {
    case 0:
      final n = r.pick([5001, 6000, 9000]);
      e.text = e.text.replaceFirst(
        '</spine>',
        '${'<itemref idref="ch1"/>' * n}</spine>',
      );
      return const Mut('package.spine-too-long', Cert.reject, _limits);
    case 1:
      e.text = e.text.replaceFirst(
        '</spine>',
        '${'<itemref idref="ch1"/>' * r.range(2, 40)}</spine>',
      );
      return const Mut('package.spine-repeats', Cert.unknown);
    case 2:
      e.text = e.text.replaceFirst(
        '</spine>',
        '<itemref idref="nope"/><itemref idref="nav"/><itemref idref="css"/></spine>',
      );
      return const Mut('package.spine-bad-idrefs', Cert.unknown);
    case 3:
      e.text = e.text.replaceAll('<itemref ', '<itemref linear="no" ');
      return const Mut('package.spine-nonlinear', Cert.unknown);
    case 4:
      e.text = e.text.replaceAll(
        RegExp(r'<item id="(ch\d+)"'),
        '<item id="ch1"',
      );
      return const Mut('package.duplicate-ids', Cert.unknown);
    default:
      e.text = e.text.replaceAll(RegExp(r'idref="[^"]*"'), 'idref=""');
      return const Mut('package.spine-empty-idrefs', Cert.reject);
  }
}

Mut _manifestFlood(Rng r, EpubBook b, FuzzCase c) {
  final n = r.pick([20001, 25000, 5000, 1000]);
  final items = StringBuffer();
  for (var i = 0; i < n; i++) {
    items.write(
      '<item id="x$i" href="x$i.xhtml" media-type="application/xhtml+xml"/>',
    );
  }
  b.opf.text = b.opf.text.replaceFirst('</manifest>', '$items</manifest>');
  return Mut(
    'package.manifest-flood',
    n > 20000 ? Cert.reject : Cert.unknown,
    n > 20000 ? _limits : null,
  );
}

Mut _hrefDamage(Rng r, EpubBook b, FuzzCase c) {
  final href = r.pick([
    '../../etc/passwd',
    '/abs/path.xhtml',
    'http://example.invalid/x.xhtml',
    'file:///etc/passwd',
    'ch1.xhtml#frag',
    '%2e%2e/%2e%2e/x.xhtml',
    'a%20b.xhtml',
    'ch1.xhtml?x=y',
    'ch%00.xhtml',
    'OEBPS/ch1.xhtml',
    '../OEBPS/ch1.xhtml',
    './ch1.xhtml',
    'ch1.xhtml/',
    r'sub\ch1.xhtml',
    '',
    ' ',
    'ch1.xhtml#',
    '#only',
    'ch\u00e91.xhtml',
    'x' * 5000,
  ]);
  final e = b.opf;
  final all = RegExp(r'<item id="ch\d+" href="[^"]*"')
      .allMatches(e.text)
      .toList();
  if (all.isEmpty) return const Mut('package.href', Cert.unknown);
  final m = r.pick(all);
  e.text = e.text.replaceRange(
    m.start,
    m.end,
    m
        .group(0)!
        .replaceFirst(
          RegExp(r'href="[^"]*"'),
          'href="${href.replaceAll('"', '&quot;')}"',
        ),
  );
  return const Mut('package.href', Cert.unknown);
}

Mut _opfDepth(Rng r, EpubBook b, FuzzCase c) {
  final n = r.range(130, 600);
  b.opf.text = b.opf.text.replaceFirst(
    '</metadata>',
    '${'<m>' * n}${'</m>' * n}</metadata>',
  );
  return const Mut('package.deep', Cert.reject);
}

Mut _opfDoctype(Rng r, EpubBook b, FuzzCase c) {
  final decl = r.pick([
    '<!DOCTYPE package [ <!ENTITY a "aaaa"> ]>',
    '<!DOCTYPE package [ <!ENTITY a "x"> <!ENTITY b "&a;&a;&a;&a;"> <!ENTITY c "&b;&b;&b;&b;"> ]>',
    '<!DOCTYPE package [ <!ENTITY x SYSTEM "file:///etc/passwd"> ]>',
    '<!DOCTYPE package [ <!ENTITY loop "&loop;"> ]>',
  ]);
  b.opf.text = b.opf.text.replaceFirst('<package', '$decl<package');
  return const Mut('package.doctype-subset', Cert.reject, _corruptOnly);
}

Mut _opfHuge(Rng r, EpubBook b, FuzzCase c) {
  final pad = StringBuffer('<!--');
  while (pad.length < 4 * 1024 * 1024 + 100) {
    pad.write('${r.sentence(40)} ');
  }
  pad.write('-->');
  b.opf.text = b.opf.text.replaceFirst('<manifest>', '$pad<manifest>');
  return const Mut('package.over-4MiB', Cert.reject, _limits);
}

Mut _opfAttributes(Rng r, EpubBook b, FuzzCase c) {
  final attrs = [for (var i = 0; i < r.range(60, 300); i++) 'a$i="v"']
      .join(' ');
  b.opf.text = b.opf.text.replaceFirst('<item ', '<item $attrs ');
  return const Mut('package.many-attributes', Cert.unknown);
}

Mut _xmlEncoding(Rng r, EpubBook b, FuzzCase c) {
  final e = r.pick([b.opf, b.container, _chapterOf(r, b)]);
  final text = e.text;
  switch (r.n(6)) {
    case 0:
      e.data = Uint8List.fromList([
        0xFF,
        0xFE,
        for (final u in text.codeUnits) ...[u & 0xFF, u >> 8],
      ]);
    case 1:
      e.data = Uint8List.fromList([
        0xFE,
        0xFF,
        for (final u in text.codeUnits) ...[u >> 8, u & 0xFF],
      ]);
    case 2:
      e.text = text.replaceFirst(
        'UTF-8',
        r.pick(['ISO-8859-1', 'bogus', 'UTF-16', 'windows-1252', 'ascii']),
      );
    case 3:
      e.data = Uint8List.fromList([...e.data, 0xFF, 0xFE, 0xC0]);
    case 4:
      e.data = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        0xEF,
        0xBB,
        0xBF,
        ...e.data,
      ]);
    default:
      final d = Uint8List.fromList(e.data);
      if (d.isNotEmpty) d[r.n(d.length)] = 0;
      e.data = d;
  }
  return const Mut('package.encoding', Cert.unknown);
}

Mut _navDamage(Rng r, EpubBook b, FuzzCase c) {
  final nav = b.byPath('OEBPS/nav.xhtml');
  final ncx = b.byPath('OEBPS/toc.ncx');
  if (nav == null && ncx == null) return const Mut('nav.none', Cert.unknown);
  final useNav = nav != null && (ncx == null || r.chance(0.5));
  final e = (useNav ? nav : ncx)!;
  final depth = r.pick([20, 130, 400]);
  switch (r.n(5)) {
    case 0:
      e.text = useNav
          ? e.text.replaceFirst(
              '<ol>',
              '${'<ol><li><a href="ch1.xhtml">x</a>' * depth}<ol>',
            )
          : e.text.replaceFirst(
              '<navMap>',
              '<navMap>${'<navPoint id="d" playOrder="1"><navLabel><text>d</text></navLabel><content src="ch1.xhtml"/>' * depth}',
            );
      return Mut('nav.deep-$depth', Cert.unknown);
    case 1:
      // Cyclic: every entry targets the navigation document itself or the
      // first chapter.
      e.text = e.text.replaceAll(
        RegExp(r'(href|src)="ch\d+\.xhtml"'),
        useNav ? 'href="nav.xhtml#x"' : 'src="toc.ncx"',
      );
      return const Mut('nav.cyclic', Cert.unknown);
    case 2:
      final n = r.pick([5001, 8000, 100]);
      final entry = useNav
          ? '<li><a href="ch1.xhtml#a">e</a></li>'
          : '<navPoint id="n" playOrder="1"><navLabel><text>e</text></navLabel><content src="ch1.xhtml"/></navPoint>';
      e.text = useNav
          ? e.text.replaceFirst('</ol>', '${entry * n}</ol>')
          : e.text.replaceFirst('</navMap>', '${entry * n}</navMap>');
      return const Mut('nav.many-entries', Cert.unknown);
    case 3:
      e.text = e.text.replaceAll(
        RegExp(r'<text>[^<]*</text>|<a [^>]*>[^<]*</a>'),
        '',
      );
      return const Mut('nav.no-labels', Cert.unknown);
    default:
      e.text = e.text.replaceAll('ch', 'zz');
      return const Mut('nav.dangling', Cert.unknown);
  }
}

Mut _chapterRemoved(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  switch (r.n(3)) {
    case 0:
      b.entries.remove(e);
    case 1:
      e.data = Uint8List(0);
    default:
      e.text = '   \n  ';
  }
  return const Mut('package.chapter-missing', Cert.unknown);
}

// ----------------------------------------------------- content documents

Mut _injections(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final s = _sentinel(c);
  final bits = <String>[
    '<script>var x="$s";</script>',
    '<script src="http://$s.invalid/x.js"></script>',
    '<p onclick="$s()">clicked</p>',
    '<p onmouseover="$s" onload="$s">hover</p>',
    '<a href="javascript:$s">js link</a>',
    '<a href="JaVaScRiPt:$s">js link two</a>',
    '<a href="vbscript:$s">vb link</a>',
    '<a href="data:text/html,$s">data link</a>',
    '<a href="file:///$s">file link</a>',
    '<img src="http://$s.invalid/a.png" alt="remote"/>',
    '<img src="data:image/png;base64,$s" alt="inline"/>',
    '<img src="file:///$s.png" alt="local"/>',
    '<img src="../../$s.png" alt="outside"/>',
    '<iframe src="http://$s.invalid/"></iframe>',
    '<object data="$s.swf"></object>',
    '<embed src="$s.swf"/>',
    '<form action="http://$s.invalid"><input type="text" value="$s"/></form>',
    '<style>p::before { content: "$s"; } @import url(http://$s.invalid/a.css);</style>',
    '<p style="background:url(http://$s.invalid/x.png); behavior:url($s)">styled</p>',
    '<svg xmlns="http://www.w3.org/2000/svg"><script>$s</script></svg>',
    '<math xmlns="http://www.w3.org/1998/Math/MathML"><annotation-xml encoding="text/html"><script>$s</script></annotation-xml></math>',
    '<base href="http://$s.invalid/"/>',
    '<meta http-equiv="refresh" content="0;url=http://$s.invalid"/>',
    '<link rel="stylesheet" href="http://$s.invalid/x.css"/>',
    '<link rel="import" href="$s.html"/>',
    '<video src="$s.mp4"></video><audio src="$s.mp3"></audio>',
    '<p xlink:href="$s">x</p>',
    '<!-- $s -->',
    '<?xml-stylesheet href="$s.css"?>',
  ];
  final n = r.range(1, 5);
  var t = e.text;
  for (var i = 0; i < n; i++) {
    final bit = r.pick(bits);
    // Where it goes: head, body start or end.
    final where = r.n(3);
    if (where == 0 && t.contains('</head>')) {
      t = t.replaceFirst('</head>', '$bit</head>');
    } else if (where == 1 && t.contains('<body>')) {
      t = t.replaceFirst('<body>', '<body>$bit');
    } else {
      t = t.replaceFirst('</body>', '$bit</body>');
    }
  }
  if (r.chance(0.3)) {
    t = t.replaceFirst(
      '<body>',
      '<body onload="$s()" style="behavior:url($s)">',
    );
  }
  e.text = t;
  return const Mut('xhtml.injections', Cert.accept);
}

Mut _brokenNesting(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  var t = e.text;
  final tags = RegExp(r'</?(p|em|b|li|ul|body|html|a|h1|table|tr|td)>')
      .allMatches(t)
      .toList();
  if (tags.isEmpty) return const Mut('xhtml.broken-nesting', Cert.unknown);
  switch (r.n(4)) {
    case 0:
      for (var i = 0; i < r.range(1, 6); i++) {
        final m = r.pick(tags);
        if (m.group(0)!.startsWith('</')) t = t.replaceFirst(m.group(0)!, '');
      }
    case 1:
      t = t.replaceAll('</p>', r.pick(['</b>', '</div>', '', '</p></p>']));
    case 2:
      t = t.replaceFirst('<body>', '<body></p></em></b></a></li>');
    default:
      t = t.replaceAll('<em>', '<b><em>').replaceAll('</b>', '</em></b></b>');
  }
  e.text = t;
  return const Mut('xhtml.broken-nesting', Cert.unknown);
}

Mut _hugeAttribute(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final size = r.pick([5000, 100000, 1500000]);
  final attr = r.pick([
    'class',
    'title',
    'id',
    'href',
    'style',
    'alt',
    'data-x',
  ]);
  e.text = e.text.replaceFirst(
    '<h1 ',
    '<h1 $attr="${r.pick(['a', 'ab c ', 'x;y:z'])}${'v' * size}" ',
  );
  return const Mut('xhtml.huge-attribute', Cert.unknown);
}

Mut _entities(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final bit = r.pick([
    '&nbsp;&copy;&hellip;&mdash;&undefined;&',
    '&#0;&#1;&#x110000;&#xD800;&#99999999999;&#x;&#;',
    '&amp;amp;&amp;lt;&lt;&gt;&quot;&apos;',
    '&#x202E;&#x200B;&#xFEFF;&#x2028;',
    '&lt;script&gt;alert(1)&lt;/script&gt;',
    '&${'a' * 5000};',
    '&#${'1' * 400};',
  ]);
  e.text = e.text.replaceFirst('</body>', '<p>$bit</p></body>');
  return const Mut('xhtml.entities', Cert.unknown);
}

/// An internal DTD subset defining entities (also nested and recursive
/// ones): refused by design, whichever the definition.
Mut _entityDefinitions(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final decl = r.pick([
    '<!DOCTYPE html [ <!ENTITY a "aaaaaaaaaa"> ]>',
    '<!DOCTYPE html [ <!ENTITY a "aaaaaaaaaa"> <!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;"> <!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;"> <!ENTITY d "&c;&c;&c;&c;&c;&c;&c;&c;&c;&c;"> ]>',
    '<!DOCTYPE html [ <!ENTITY loop "x &loop; y"> ]>',
    '<!DOCTYPE html [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>',
    '<!DOCTYPE html [ <!ENTITY % p "<!ENTITY q \'v\'>"> %p; ]>',
    '<!DOCTYPE html [ <!ELEMENT html ANY> <!ATTLIST p id ID #IMPLIED> ]>',
  ]);
  var t = e.text.replaceAll('<!DOCTYPE html>', '');
  t = t.replaceFirst('<html', '$decl<html');
  t = t.replaceFirst('</body>', '<p>&a;&b;&c;&d;&loop;&xxe;&q;</p></body>');
  e.text = t;
  return const Mut('xhtml.entity-definitions', Cert.reject, _corruptOnly);
}

Mut _namespaces(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  var t = e.text;
  switch (r.n(5)) {
    case 0:
      t = t
          .replaceAll(
            '<html xmlns="http://www.w3.org/1999/xhtml"',
            '<h:html xmlns:h="http://www.w3.org/1999/xhtml"',
          )
          .replaceAll('</html>', '</h:html>')
          .replaceAll(RegExp('<(/?)(head|body|p|h1|title)'), r'<$1h:$2');
    case 1:
      t = t.replaceAll(RegExp(r'xmlns(:\w+)?="[^"]*"'), '');
    case 2:
      t = t.replaceFirst(
        '<body>',
        '<body>${'<div xmlns="urn:x:${r.n(9)}">' * r.range(1, 30)}${'</div>' * 0}',
      );
    case 3:
      t = t.replaceFirst(
        '<html ',
        '<html ${[for (var i = 0; i < r.range(100, 1200); i++) 'xmlns:n$i="urn:n:$i"'].join(' ')} ',
      );
    default:
      t = t.replaceFirst(
        '<body>',
        '<body><svg xmlns="http://www.w3.org/2000/svg"><text>vector</text></svg><math xmlns="http://www.w3.org/1998/Math/MathML"><mi>x</mi></math>',
      );
  }
  e.text = t;
  return const Mut('xhtml.namespaces', Cert.unknown);
}

Mut _deepNesting(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final tag = r.pick([
    'div',
    'span',
    'blockquote',
    'ul><li',
    'b',
    'section',
    'table><tr><td',
    'em',
  ]);
  final open = '<$tag>';
  final closeTag = tag
      .split('><')
      .map((t) => t.split(' ').first)
      .toList()
      .reversed
      .map((t) => '</$t>')
      .join();
  final n = r.pick([50, 200, 255, 257, 600, 3000]);
  e.text = e.text.replaceFirst(
    '<body>',
    '<body>${open * n}deep text${closeTag * n}',
  );
  return Mut('xhtml.deep-$n', Cert.unknown);
}

Mut _manyElements(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final n = r.pick([20000, 40000, 60000]);
  final bit = r.pick([
    '<b></b>',
    '<p>x</p>',
    '<br/>',
    '<span>y</span>',
    '<a href="#t">z</a>',
    '<i/>',
  ]);
  e.text = e.text.replaceFirst('</body>', '${bit * n}</body>');
  return const Mut('xhtml.many-elements', Cert.unknown);
}

Mut _bigChapter(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final target = r.pick([300000, 1000000, 2500000]);
  final sb = StringBuffer();
  while (sb.length < target) {
    sb.write('<p>${r.sentence(60)}.</p>');
  }
  e.text = e.text.replaceFirst('</body>', '$sb</body>');
  return const Mut('xhtml.big-chapter', Cert.unknown);
}

Mut _linkPatterns(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final bit = r.pick([
    '<a href="#">x</a><a href="#nowhere">y</a><a href="">z</a><a>w</a>',
    '<a href="ch1.xhtml#top1">self</a><a href="ch99.xhtml">missing</a>',
    '<p id="a"><a href="#b">to b</a></p><p id="b"><a href="#a">to a</a></p>',
    '<a epub:type="noteref" href="#n1">1</a><aside epub:type="footnote" id="n1"><a href="#r1" epub:type="backlink">\u21A9</a></aside><a id="r1" href="#n1">2</a>',
    '<a epub:type="noteref" href="#n2">1</a><aside id="n2" epub:type="footnote"><a epub:type="noteref" href="#n2">again</a></aside>',
    '<a href="http://${'h' * 3000}.example/">long</a>',
    '<a href="${'../' * 50}x.xhtml">up</a>',
    '<a href="ch1.xhtml#${'f' * 5000}">frag</a>',
    '<a href="mailto:a@b.c">mail</a><a href="tel:123">tel</a><a href="ftp://x/y">ftp</a><a href="HTTP://X.EXAMPLE/">caps</a>',
    '<a href="nav.xhtml">nav</a><a href="style.css">css</a><a href="content.opf">opf</a>',
  ]);
  e.text = e.text.replaceFirst('</body>', '$bit</body>');
  return const Mut('xhtml.link-patterns', Cert.unknown);
}

/// Content that hits the per-block, table and list limits of the model: the
/// independent check then confirms the normaliser held them.
Mut _limitStress(Rng r, EpubBook b, FuzzCase c) {
  final e = _chapterOf(r, b);
  final bit = switch (r.n(8)) {
    0 => '<p>${'<a href="http://x.example/">l</a> ' * r.pick([150, 2000])}</p>',
    1 => '<p>${'<b>s</b>' * r.pick([1500, 5000])}</p>',
    2 => '<p>${'w' * r.pick([1500, 30000, 200000])}</p>',
    3 => '<p>${'a ' * 30000}</p>',
    4 =>
      '<table>${'<tr><td>c</td></tr>' * r.pick([101, 10001, 12000])}</table>',
    5 => '<table><tr>${'<td>c</td>' * r.pick([101, 300])}</tr></table>',
    6 => '<ul>${'<li>i</li>' * r.pick([150, 100001])}</ul>',
    _ =>
      '<p>${'<b>' * 40}nested${'</b>' * 40}</p>${'<blockquote>' * 30}inner${'</blockquote>' * 30}${'<ul><li>' * 30}x${'</li></ul>' * 30}',
  };
  e.text = e.text.replaceFirst('</body>', '$bit</body>');
  return const Mut('xhtml.limit-stress', Cert.unknown);
}

// -------------------------------------------------------------------- css

Mut _cssJunk(Rng r, EpubBook b, FuzzCase c) {
  final s = _sentinel(c);
  final css = r.pick([
    '}}}{{{ ;;; @@@ ::: !!!',
    'p { margin: ',
    '@media screen { @media print { @media all { @media x { @media y { p { margin: 0 } } } } } }',
    '@import "ch1.xhtml"; @import "style.css"; @import url(http://$s.invalid/a.css);',
    '${'a ' * 5000} { color: red }',
    '${List.generate(100, (i) => 'p:nth-child($i)').join(', ')} { margin: 0 }',
    'p { margin: ${'9' * 400}px; text-indent: -${'9' * 100}em; font-size: 1e999px }',
    'p::after { content: "$s" } p { background: url(http://$s.invalid/x) }',
    String.fromCharCodes([for (var i = 0; i < 600; i++) r.n(0x7F)]).replaceAll(
      RegExp('display|visibility|hidden|none', caseSensitive: false),
      'x',
    ),
    '/* ${r.sentence(15000)} */ p { margin: 0 }',
    [for (var i = 0; i < 20000; i++) '.k$i {margin:${i % 7}px}'].join('\n'),
    '${'* ' * 2000}p { margin: 0 }',
    '@charset "bogus"; @font-face { src: url(http://$s.invalid/f.ttf) } @page { margin: 0 }',
  ]);
  final e = b.byPath('OEBPS/style.css');
  if (e == null) return const Mut('css.junk', Cert.unknown);
  e.text = r.chance(0.5) ? css : '${e.text}\n$css';
  return const Mut('css.junk', Cert.accept);
}

Mut _cssOversize(Rng r, EpubBook b, FuzzCase c) {
  final e = b.byPath('OEBPS/style.css');
  if (e == null) return const Mut('css.oversize', Cert.unknown);
  final sb = StringBuffer();
  final size = r.pick([1024 * 1024 + 10, 3 * 1024 * 1024, 5 * 1024 * 1024]);
  var i = 0;
  while (sb.length < size) {
    sb.write('.${r.text(6)}$i { margin: ${r.n(9)}px }\n');
    i++;
  }
  e.text = sb.toString();
  return const Mut('css.oversize', Cert.accept);
}

// ------------------------------------------------------------------ images

EEntry? _imageEntry(Rng r, EpubBook b) {
  final images = [
    for (final e in b.entries)
      if (e.path.startsWith('OEBPS/img/')) e,
  ];
  return images.isEmpty ? null : r.pick(images);
}

Mut _imageWrongType(Rng r, EpubBook b, FuzzCase c) {
  final e = _imageEntry(r, b);
  if (e == null) return const Mut('image.wrong-type', Cert.unknown);
  switch (r.n(5)) {
    case 0:
      e.data = Uint8List.fromList(utf8.encode('this is not an image'));
    case 1:
      e.data = Uint8List(0);
    case 2:
      e.data = Uint8List.fromList(
        img.encodeJpg(img.Image(width: 4, height: 4)),
      );
    case 3:
      e.data = Uint8List.fromList(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg"><script>x</script></svg>',
        ),
      );
    default:
      e.data = Uint8List.fromList(
        img.encodeGif(img.Image(width: 3, height: 3)),
      );
  }
  return const Mut('image.wrong-type', Cert.accept);
}

Mut _imageSizeLie(Rng r, EpubBook b, FuzzCase c) {
  final e = _imageEntry(r, b);
  if (e == null) return const Mut('image.size-lie', Cert.unknown);
  final w = r.pick([0, 1, 40000, 65535, 32769, 7000, 0x7FFFFFFF]);
  final h = r.pick([0, 1, 40000, 65535, 32769, 7000, 0x7FFFFFFF]);
  final d = Uint8List.fromList(e.data);
  if (r.chance(0.5) && d.length > 24) {
    d.put32(16, w);
    d.put32(20, h);
  } else if (d.length > 10) {
    d.put16(6, w);
    d.put16(8, h);
  }
  e.data = d;
  return const Mut('image.size-lie', Cert.accept);
}

Mut _manyImages(Rng r, EpubBook b, FuzzCase c) {
  final n = r.pick([1001, 1100, 300]);
  final items = StringBuffer();
  final body = StringBuffer();
  final png = _png(r, w: 2, h: 2);
  final tag = b.entries.any((e) => e.path == 'OEBPS/img/m0.png') ? 'n' : 'm';
  for (var i = 0; i < n; i++) {
    b.entries.add(EEntry('OEBPS/img/$tag$i.png', png, method: 0));
    items.write(
      '<item id="$tag$i" href="img/$tag$i.png" media-type="image/png"/>',
    );
    body.write('<img src="img/$tag$i.png" alt="$tag$i"/>');
  }
  b.opf.text = b.opf.text.replaceFirst('</manifest>', '$items</manifest>');
  final e = _chapterOf(r, b);
  e.text = e.text.replaceFirst('</body>', '<p>$body</p></body>');
  return const Mut('image.many', Cert.accept);
}

Mut _imageDamage(Rng r, EpubBook b, FuzzCase c) {
  final e = _imageEntry(r, b);
  if (e == null) return const Mut('image.damage', Cert.unknown);
  final d = Uint8List.fromList(e.data);
  if (d.isEmpty) {
    return const Mut('image.damage', Cert.accept);
  }
  switch (r.n(3)) {
    case 0:
      e.data = Uint8List.sublistView(d, 0, d.length ~/ 2);
    case 1:
      for (var i = 0; i < 4; i++) {
        d[r.n(d.length)] = r.n(256);
      }
      e.data = d;
    default:
      e.data = Uint8List.fromList([...d, ...r.bytes(100)]);
  }
  return const Mut('image.damage', Cert.accept);
}

Mut _bigImage(Rng r, EpubBook b, FuzzCase c) {
  final e = _imageEntry(r, b);
  if (e == null) return const Mut('image.big', Cert.unknown);
  final w = r.pick([1700, 2400, 3500]);
  final h = r.pick([1700, 2000, 3000]);
  e.data = _png(r, w: w, h: h);
  return const Mut('image.big', Cert.accept);
}
