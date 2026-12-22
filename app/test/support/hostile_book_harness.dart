// Hostile books for the reader security tests (add-companion-texts task
// 2.20, spec "Ebook content is never executed or fetched", design D4 and
// D15): EPUB, MOBI and TXT bytes generated here, converted by the REAL
// production converter on the test isolate (the code the ingest isolate
// runs), with a recorder that counts every network, socket and file attempt.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;

import '../features/player/text/reader_fixtures.dart';
import 'companion_text_wiring_rig.dart' show storedZip;

/// Counts every attempt to reach the network: an HTTP client, a socket
/// connection or a server socket. Each attempt is refused (throws), so a
/// fetch can never succeed, and recorded, so a test can say how many there
/// were. It also records every path the code under test turns into a
/// [File], [Directory] or [Link], so a test can prove a file outside the
/// book was never touched.
final class NetworkRecorder {
  /// What was attempted, in order (`http`, `socket host:port`, `bind`).
  final List<String> attempts = [];

  /// Every path given to `File()`, `Directory()`, `Link()` or a stat while
  /// the recorder was installed.
  final List<String> paths = [];

  late final HttpOverrides http = _RecordingHttpOverrides(this);
  late final IOOverrides io = _RecordingIoOverrides(this);

  /// Runs [body] with the recorder installed in its zone.
  Future<T> run<T>(Future<T> Function() body) =>
      HttpOverrides.runWithHttpOverrides(
        () => IOOverrides.runWithIOOverrides(body, io),
        http,
      );

  HttpOverrides? _previousHttp;
  IOOverrides? _previousIo;
  bool _installed = false;

  /// Installs the recorder for the whole isolate (widget tests: the
  /// binding installs its own HTTP overrides, this replaces them). Undo
  /// with [uninstall].
  void install() {
    if (_installed) return;
    _installed = true;
    _previousHttp = HttpOverrides.current;
    _previousIo = IOOverrides.current;
    HttpOverrides.global = http;
    IOOverrides.global = io;
  }

  /// Puts back what [install] replaced.
  void uninstall() {
    if (!_installed) return;
    _installed = false;
    HttpOverrides.global = _previousHttp;
    IOOverrides.global = _previousIo;
  }
}

final class _RecordingHttpOverrides extends HttpOverrides {
  _RecordingHttpOverrides(this._recorder);
  final NetworkRecorder _recorder;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    _recorder.attempts.add('http');
    throw StateError('TXT-220: the reader opened an HTTP client');
  }
}

final class _RecordingIoOverrides extends IOOverrides {
  _RecordingIoOverrides(this._recorder);
  final NetworkRecorder _recorder;

  Never _refuse(String what) {
    _recorder.attempts.add(what);
    throw StateError('TXT-220: the reader attempted $what');
  }

  @override
  Future<Socket> socketConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
    Duration? timeout,
  }) => _refuse('socket $host:$port');

  @override
  Future<ConnectionTask<Socket>> socketStartConnect(
    dynamic host,
    int port, {
    dynamic sourceAddress,
    int sourcePort = 0,
  }) => _refuse('socket $host:$port');

  @override
  Future<ServerSocket> serverSocketBind(
    dynamic address,
    int port, {
    int backlog = 0,
    bool v6Only = false,
    bool shared = false,
  }) => _refuse('bind $address:$port');

  @override
  File createFile(String path) {
    _recorder.paths.add(path);
    return super.createFile(path);
  }

  @override
  Directory createDirectory(String path) {
    _recorder.paths.add(path);
    return super.createDirectory(path);
  }

  @override
  Link createLink(String path) {
    _recorder.paths.add(path);
    return super.createLink(path);
  }

  @override
  Future<FileStat> stat(String path) {
    _recorder.paths.add(path);
    return super.stat(path);
  }

  @override
  FileStat statSync(String path) {
    _recorder.paths.add(path);
    return super.statSync(path);
  }

  @override
  Future<FileSystemEntityType> fseGetType(String path, bool followLinks) {
    _recorder.paths.add(path);
    return super.fseGetType(path, followLinks);
  }

  @override
  FileSystemEntityType fseGetTypeSync(String path, bool followLinks) {
    _recorder.paths.add(path);
    return super.fseGetTypeSync(path, followLinks);
  }
}

/// Records every path the converter reads, lists or stats.
final class PathRecordingFileSystem implements ImportFileSystem {
  PathRecordingFileSystem([this.inner = const IoImportFileSystem()]);

  final ImportFileSystem inner;

  /// Every path read, statted, listed or resolved, in order.
  final List<String> reads = [];

  /// Every path written or created.
  final List<String> writes = [];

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
  Future<List<String>> list(String path) {
    reads.add(path);
    return inner.list(path);
  }

  @override
  Future<String> resolveLinks(String path) {
    reads.add(path);
    return inner.resolveLinks(path);
  }

  @override
  Future<ChunkWriter> createWrite(String path) {
    writes.add(path);
    return inner.createWrite(path);
  }

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) {
    writes.add(path);
    return inner.createDirectory(path, recursive: recursive);
  }

  @override
  Future<void> rename(String from, String to) {
    writes.add(to);
    return inner.rename(from, to);
  }

  @override
  Future<void> delete(String path) => inner.delete(path);
}

/// A book converted by the production converter: the chapters read back
/// from the cache it wrote, and where everything lives.
final class ConvertedHostileBook {
  ConvertedHostileBook({
    required this.root,
    required this.sourcePath,
    required this.stagingDirectory,
    required this.result,
    required this.manifest,
    required this.chapters,
    required this.fileSystem,
  });

  /// The temporary folder holding everything; deleted by [dispose].
  final Directory root;

  /// The hostile file as the user picked it.
  final String sourcePath;

  /// The ingest's staging directory (`text/chapters` is the cache).
  final String stagingDirectory;

  final TextPrepareResult result;

  /// The chapter list, or null when the book was refused.
  final TextManifest? manifest;

  /// Every chapter, read back from the cache files.
  final List<TextChapter> chapters;

  /// What the converter read and wrote.
  final PathRecordingFileSystem fileSystem;

  /// The per-chapter cache folder; images are `img/<name>` below it.
  String get chaptersDirectory =>
      '$stagingDirectory/${TextStagingLayout.text}/'
      '${TextStagingLayout.chapters}';

  Future<void> dispose() => root.delete(recursive: true);
}

/// A fresh temporary folder with a canary file next to where the book will
/// be: hostile books name it, and nothing may ever read it.
Future<({Directory root, String canary})> hostileFolder() async {
  final root = await Directory.systemTemp.createTemp('golpo-txt220-');
  final canary = File('${root.path}/canary.png');
  await canary.writeAsBytes(onePixelPngBytes);
  return (root: root, canary: canary.path);
}

/// Writes [bytes] as [name] in [root], then runs the ingest worker stages
/// (sniff, validate, convert, write the cache) IN THIS ISOLATE with the
/// production converter, and reads every chapter back from the cache.
/// Everything runs inside [recorder]'s zone.
Future<ConvertedHostileBook> convertHostileBook(
  Directory root,
  String name,
  List<int> bytes, {
  required NetworkRecorder recorder,
}) => recorder.run(() async {
  final source = File('${root.path}/picked/$name');
  await source.create(recursive: true);
  await source.writeAsBytes(bytes);
  final fs = PathRecordingFileSystem();
  final staging = '${root.path}/staging';
  final result = await runTextPrepareJob(
    TextPrepareJob(
      source: TextFileSource(
        path: source.path,
        sizeBytes: bytes.length,
        displayName: name,
      ),
      stagingDirectory: staging,
    ),
    fileSystem: fs,
    inflater: createIoZipInflater,
    converter: productionTextConverter(),
    isCancelled: () => false,
  );
  TextManifest? manifest;
  final chapters = <TextChapter>[];
  if (result is TextPrepared) {
    final store = TextCacheStore(
      const IoImportFileSystem(),
      '$staging/${TextStagingLayout.text}/${TextStagingLayout.chapters}',
    );
    final open = await store.open(
      currentVersion: currentConverterVersion(result.format),
    );
    if (open is! TextCacheReady) throw StateError('cache: $open');
    manifest = open.manifest;
    for (var i = 0; i < manifest.chapters.length; i++) {
      final read = await store.readChapter(manifest, i);
      if (read is! TextChapterReady) throw StateError('chapter $i: $read');
      chapters.add(read.chapter);
    }
  }
  return ConvertedHostileBook(
    root: root,
    sourcePath: source.path,
    stagingDirectory: staging,
    result: result,
    manifest: manifest,
    chapters: chapters,
    fileSystem: fs,
  );
});

/// A 1 by 1 opaque PNG.
final Uint8List onePixelPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA'
  'hKmMIQAAAABJRU5ErkJggg==',
);

/// A PNG of a few dozen bytes that declares [width] by [height] pixels: a
/// decompression bomb if anything believed it.
Uint8List pngDeclaring(int width, int height) {
  final out = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> data) {
    final typeBytes = ascii.encode(type);
    final len = ByteData(4)..setUint32(0, data.length);
    final crc = ByteData(4)
      ..setUint32(0, zipCrc32Update(0, [...typeBytes, ...data]));
    out
      ..add(len.buffer.asUint8List())
      ..add(typeBytes)
      ..add(data)
      ..add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', [0x78, 0x9C, 0x63, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01]);
  chunk('IEND', const []);
  return out.toBytes();
}

/// Every marker a hostile construct carries; none may reach the model or
/// the screen.
const hostileMarker = 'EVIL';

/// The external address the Links chapter offers to open.
const hostileWebLink = 'https://example.org/page';

/// The plain-http address of the Links chapter.
const hostilePlainHttpLink = 'http://example.org/plain';

/// External addresses a book may name that must never be offered: each is
/// dropped by the converter and refused by the reader.
const hostileBlockedLinks = <String>[
  'file:///etc/passwd',
  'content://com.android.contacts/contacts',
  'intent://scan/#Intent;scheme=zxing;package=com.evil;end',
  'tel:+15555550100',
  'sms:+15555550100?body=EVIL',
  'mailto:victim@example.org?subject=EVIL',
  'javascript:alert(1)',
  'JaVaScRiPt:alert(1)',
  ' javascript:alert(1)',
  'data:text/html;base64,PHNjcmlwdD5hbGVydCgxKTwvc2NyaXB0Pg==',
  'blob:https://example.org/0b9d1f6e',
  'golpo://settings/plugins',
  'myapp://open?x=1',
  'market://details?id=com.evil',
  'ftp://example.org/file',
  'ws://example.org/socket',
  '//example.org/protocol-relative',
  'https:example.org',
  'https:///no-host',
  'https://good.example@evil.example/',
  'https://user:pass@evil.example/',
  'https://example.org/\u202Egnp.exe',
  'https://example.org/a\nb',
  'https://example.org/a\u0000b',
  'https://example.org/\u2066x\u2069',
];

String _xhtml(String title, String body, {String head = ''}) =>
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops" '
    'xmlns:svg="http://www.w3.org/2000/svg" '
    'xmlns:xlink="http://www.w3.org/1999/xlink">'
    '<head><title>$title</title>$head</head><body>$body</body></html>';

String _attr(String v) => v
    .replaceAll('&', '&amp;')
    .replaceAll('"', '&quot;')
    .replaceAll('<', '&lt;')
    .replaceAll('\n', '&#10;');

/// Chapter 1: everything that could run.
String _scriptChapter() => _xhtml(
  'Script',
  '<h1 onclick="EVIL_H1()">Script</h1>'
      '<p>Visible script text.</p>'
      '<script>EVIL_SCRIPT()</script>'
      '<script src="https://tracker.example/EVIL.js"/>'
      '<p onclick="EVIL_ONCLICK()" onload="EVIL_ONLOAD()" '
      'onmouseover="EVIL_HOVER()">Visible handler text.</p>'
      '<p><img src="pic.png" alt="A picture" onerror="EVIL_ONERROR()" '
      'onload="EVIL_IMGLOAD()"/></p>'
      '<p><a href="javascript:EVIL_JS()">Visible js link</a> '
      '<a href="java&#x09;script:EVIL_TAB()">Visible tab link</a> '
      '<a xlink:href="javascript:EVIL_XLINK()">Visible xlink</a></p>'
      '<p><img src="javascript:EVIL_IMGJS()" alt="EVIL_ALT"/></p>'
      '<iframe src="https://EVIL_IFRAME.example/">EVIL_IFRAME_TEXT</iframe>'
      '<iframe srcdoc="&lt;script&gt;EVIL_SRCDOC()&lt;/script&gt;"/>'
      '<object data="EVIL.swf" type="application/x-shockwave-flash">'
      '<param name="movie" value="EVIL_PARAM"/>EVIL_OBJECT</object>'
      '<embed src="https://EVIL_EMBED.example/x.swf"/>'
      '<form action="https://EVIL_FORM.example/"><input name="EVIL_INPUT"/>'
      '<button formaction="javascript:EVIL_BUTTON()">EVIL_BUTTON</button></form>'
      '<meta http-equiv="refresh" content="0;url=https://EVIL_REFRESH.example/"/>'
      '<base href="https://EVIL_BASE.example/"/>'
      '<svg:svg width="10" height="10" onload="EVIL_SVGLOAD()">'
      '<svg:script>EVIL_SVG_SCRIPT()</svg:script>'
      '<svg:a xlink:href="javascript:EVIL_SVG_A()"><svg:text>EVIL_SVG_TEXT</svg:text></svg:a>'
      '<svg:foreignObject><p>EVIL_FOREIGN</p></svg:foreignObject>'
      '<svg:animate attributeName="href" to="javascript:EVIL_ANIMATE()"/>'
      '<svg:set attributeName="onclick" to="EVIL_SET()"/>'
      '</svg:svg>'
      '<math xmlns="http://www.w3.org/1998/Math/MathML">'
      '<maction actiontype="statusline" xlink:href="javascript:EVIL_MATH()">'
      '<mi>EVIL_MI</mi></maction></math>'
      '<p style="width:expression(EVIL_EXPR());'
      'background:url(javascript:EVIL_CSSJS)">Visible styled text.</p>'
      '<p class="hostile">Visible class text.</p>'
      '<template><p>EVIL_TEMPLATE</p></template>'
      '<noscript><p>EVIL_NOSCRIPT</p></noscript>',
  head:
      '<script>EVIL_HEAD()</script>'
      '<meta http-equiv="refresh" content="0;url=javascript:EVIL_HEADMETA()"/>'
      '<base href="javascript:EVIL_HEADBASE()"/>'
      '<style>@import url("https://tracker.example/EVIL_IMPORT.css");'
      '.hostile{width:expression(EVIL_HEADEXPR());'
      'background:url(javascript:EVIL_HEADBG);behavior:url(EVIL.htc);'
      '-moz-binding:url(EVIL.xml#x)}</style>',
);

/// Chapter 2: everything that could fetch.
String _networkChapter(String canary) => _xhtml(
  'Network',
  '<h1>Network</h1>'
      '<p>Visible network text.</p>'
      '<p><img src="http://tracker.example/EVIL_HTTP.gif" alt="EVIL_A1"/>'
      '<img src="https://tracker.example/pixel.gif" alt="EVIL_A2"/>'
      '<img src="//tracker.example/EVIL_REL.gif" alt="EVIL_A3"/>'
      '<img src="ftp://tracker.example/EVIL_FTP.gif" alt="EVIL_A4"/>'
      '<img srcset="https://tracker.example/EVIL_SRCSET.gif 2x" alt="EVIL_A5"/>'
      '<img src="remote-item.png" alt="Local item picture"/></p>'
      '<picture><source srcset="https://tracker.example/EVIL_PIC.gif"/></picture>'
      '<audio src="https://tracker.example/EVIL.mp3" autoplay="autoplay">'
      '<source src="https://tracker.example/EVIL2.mp3"/>EVIL_AUDIO</audio>'
      '<video src="https://tracker.example/EVIL.mp4" '
      'poster="https://tracker.example/EVIL_POSTER.png">EVIL_VIDEO</video>'
      '<svg:svg><svg:image href="https://tracker.example/EVIL_SVGIMG.png"/>'
      '<svg:image xlink:href="https://tracker.example/EVIL_XLINKIMG.png"/>'
      '</svg:svg>'
      '<p style="background:url(https://tracker.example/EVIL_BG.png)">'
      'Visible background text.</p>'
      '<p class="beacon">Visible beacon text.</p>'
      '<p><img src="pic.png" alt="The book picture"/></p>'
      '<p><img src="bomb.png" alt="Bomb picture"/></p>'
      '<p><img src="../../canary.png" alt="Escape one"/>'
      '<img src="../../../../../../../../${canary.substring(1)}" alt="Escape two"/>'
      '<img src="$canary" alt="Escape three"/>'
      '<img src="file://$canary" alt="Escape four"/>'
      '<img src="%2E%2E/%2E%2E/canary.png" alt="Escape five"/>'
      '<img src="..\\..\\canary.png" alt="Escape six"/></p>',
  head:
      '<link rel="stylesheet" href="style.css"/>'
      '<link rel="stylesheet" href="https://tracker.example/EVIL_LINK.css"/>'
      '<link rel="stylesheet" href="//tracker.example/EVIL_LINK2.css"/>'
      '<link rel="prefetch" href="https://tracker.example/EVIL_PREFETCH"/>'
      '<link rel="preconnect" href="https://tracker.example/"/>'
      '<link rel="dns-prefetch" href="//tracker.example/"/>'
      '<link rel="icon" href="https://tracker.example/EVIL.ico"/>'
      '<style>@font-face{font-family:Evil;'
      'src:url(https://tracker.example/EVIL.woff2)}'
      '.beacon{background-image:url("https://tracker.example/EVIL_B.png");'
      'list-style-image:url(//tracker.example/EVIL_L.png);'
      'cursor:url(https://tracker.example/EVIL_C.cur),auto;'
      'font-family:Evil}</style>',
);

/// Chapter 3: links of every kind.
String _linksChapter() {
  final blocked = StringBuffer();
  for (var i = 0; i < hostileBlockedLinks.length; i++) {
    // A NUL cannot be written in XML; the tampered-cache tests cover it.
    if (hostileBlockedLinks[i].contains('\u0000')) continue;
    blocked.write(
      '<a href="${_attr(hostileBlockedLinks[i])}">Blocked link $i</a> ',
    );
  }
  return _xhtml(
    'Links',
    '<h1>Links</h1>'
        '<p>Read <a href="$hostileWebLink">the web page</a> now.</p>'
        '<p>Or <a href="$hostilePlainHttpLink">the plain page</a>.</p>'
        '<p>Or <a href="https://evil.example/login">https://good.example/login</a>.</p>'
        '<p>$blocked</p>'
        '<p>Go to <a href="spoof.xhtml#target">the target</a> in the book.</p>'
        '<p>Escape to <a href="../../Texts/other/chapters/0.json">another text</a>, '
        '<a href="../other.epub#x">another book</a>, '
        '<a href="/Texts/other/original.epub">an absolute path</a>, '
        '<a href="missing.xhtml#nowhere">a missing chapter</a>.</p>',
  );
}

/// Chapter 4: text that tries to spoof, and text that tries to hang.
String _spoofChapter() => _xhtml(
  'Spoof',
  '<h1>Spoof</h1>'
      '<p id="target">Target paragraph.</p>'
      '<p>Right to left override: \u202Etxt.exe\u202C and isolate '
      '\u2067abc\u2069 and zero width \u200B\u200C\u200D\uFEFF joins.</p>'
      '<p>Unclosed override at the end \u202E</p>'
      '<p>After the override paragraph.</p>'
      '<p>${'W' * 50000}</p>'
      '<p>${List.filled(2000, '<b>b</b><i>i</i>').join()}</p>',
);

String _nav() => _xhtml(
  'Contents',
  '<nav epub:type="toc"><ol>'
      '<li><a href="script.xhtml">Script \u202Eevil\u202C\u200B</a></li>'
      '<li><a href="network.xhtml">Network</a></li>'
      '<li><a href="links.xhtml">Links</a></li>'
      '<li><a href="spoof.xhtml">Spoof\u0007\u2066 title\u2069</a></li>'
      '<li><a href="https://tracker.example/EVIL_NAV.xhtml">EVIL nav</a></li>'
      '<li><a href="javascript:EVIL_NAVJS()">EVIL nav js</a></li>'
      '</ol></nav>',
);

const _container =
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<container version="1.0" '
    'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
    '<rootfile full-path="OEBPS/content.opf" '
    'media-type="application/oebps-package+xml"/></rootfiles></container>';

String _opf(String canary) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
    'unique-identifier="id">'
    '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
    '<dc:identifier id="id">golpo-txt-220-hostile</dc:identifier>'
    '<dc:title>Hostile \u202EBook</dc:title>'
    '<dc:language>en</dc:language></metadata>'
    '<manifest>'
    '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" '
    'properties="nav"/>'
    '<item id="script" href="script.xhtml" media-type="application/xhtml+xml" '
    'properties="scripted svg mathml remote-resources"/>'
    '<item id="network" href="network.xhtml" '
    'media-type="application/xhtml+xml" properties="remote-resources"/>'
    '<item id="links" href="links.xhtml" media-type="application/xhtml+xml"/>'
    '<item id="spoof" href="spoof.xhtml" media-type="application/xhtml+xml"/>'
    '<item id="css" href="style.css" media-type="text/css"/>'
    '<item id="pic" href="pic.png" media-type="image/png"/>'
    '<item id="bomb" href="bomb.png" media-type="image/png"/>'
    '<item id="r1" href="https://tracker.example/EVIL_ITEM.css" '
    'media-type="text/css"/>'
    '<item id="r2" href="remote-item.png" media-type="image/png" '
    'fallback="r3"/>'
    '<item id="r3" href="https://tracker.example/EVIL_ITEM.png" '
    'media-type="image/png"/>'
    '<item id="r4" href="../../canary.png" media-type="image/png"/>'
    '<item id="r5" href="file://$canary" media-type="image/png"/>'
    '<item id="r6" href="$canary" media-type="image/png"/>'
    '<item id="r7" href="//tracker.example/EVIL_ITEM.xhtml" '
    'media-type="application/xhtml+xml"/>'
    '</manifest>'
    '<spine><itemref idref="script"/><itemref idref="network"/>'
    '<itemref idref="links"/><itemref idref="spoof"/>'
    '<itemref idref="r7"/></spine></package>';

const _styleCss =
    '@import url(https://tracker.example/EVIL_CSSIMPORT.css);'
    '@import "//tracker.example/EVIL_CSSIMPORT2.css";'
    '@font-face{font-family:Evil2;src:url("https://tracker.example/EVIL2.woff")}'
    'p{background:url(https://tracker.example/EVIL_P.png)}'
    'h1{content:url(https://tracker.example/EVIL_H.png);font-weight:bold}';

/// The hostile EPUB: four chapters (Script, Network, Links, Spoof) that
/// name [canary] in every way a book could.
Uint8List hostileEpub(String canary) => storedZip([
  ('mimetype', ascii.encode('application/epub+zip')),
  ('META-INF/container.xml', utf8.encode(_container)),
  ('OEBPS/content.opf', utf8.encode(_opf(canary))),
  ('OEBPS/nav.xhtml', utf8.encode(_nav())),
  ('OEBPS/script.xhtml', utf8.encode(_scriptChapter())),
  ('OEBPS/network.xhtml', utf8.encode(_networkChapter(canary))),
  ('OEBPS/links.xhtml', utf8.encode(_linksChapter())),
  ('OEBPS/spoof.xhtml', utf8.encode(_spoofChapter())),
  ('OEBPS/style.css', utf8.encode(_styleCss)),
  ('OEBPS/pic.png', onePixelPngBytes),
  ('OEBPS/bomb.png', pngDeclaring(100000, 100000)),
  ('OEBPS/remote-item.png', onePixelPngBytes),
]);

/// An EPUB whose chapter declares an external entity and a remote DTD: it
/// is refused, and nothing is fetched.
Uint8List externalEntityEpub(String canary) => storedZip([
  ('mimetype', ascii.encode('application/epub+zip')),
  ('META-INF/container.xml', utf8.encode(_container)),
  (
    'OEBPS/content.opf',
    utf8.encode(
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<!DOCTYPE package SYSTEM "https://tracker.example/EVIL_OPF.dtd">'
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" '
      'unique-identifier="id"><metadata '
      'xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:identifier id="id">x</dc:identifier><dc:title>X</dc:title>'
      '</metadata><manifest><item id="c" href="c.xhtml" '
      'media-type="application/xhtml+xml"/></manifest>'
      '<spine><itemref idref="c"/></spine></package>',
    ),
  ),
  (
    'OEBPS/c.xhtml',
    utf8.encode(
      '<?xml version="1.0"?>'
      '<!DOCTYPE html [ <!ENTITY xxe SYSTEM "file://$canary"> '
      '<!ENTITY web SYSTEM "https://tracker.example/EVIL_ENTITY"> ]>'
      '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
      '<p>&xxe; &web;</p></body></html>',
    ),
  ),
]);

/// A minimal MOBI 6 (uncompressed, UTF-8) whose text is [html].
Uint8List mobiOf(String html, {String title = 'Hostile MOBI'}) {
  final text = utf8.encode(html);
  final titleBytes = utf8.encode(title);
  const mobiHeaderLength = 232;
  final rec0 = ByteData(16 + mobiHeaderLength + titleBytes.length + 2)
    ..setUint16(0, 1) // no compression
    ..setUint32(4, text.length)
    ..setUint16(8, 1) // one text record
    ..setUint16(10, 4096)
    ..setUint16(12, 0); // no encryption
  for (var i = 0; i < 4; i++) {
    rec0.setUint8(16 + i, 'MOBI'.codeUnitAt(i));
  }
  rec0
    ..setUint32(20, mobiHeaderLength)
    ..setUint32(24, 2) // a book
    ..setUint32(28, 65001) // UTF-8
    ..setUint32(36, 6) // MOBI 6
    ..setUint32(84, 16 + mobiHeaderLength)
    ..setUint32(88, titleBytes.length);
  final record0 = rec0.buffer.asUint8List()
    ..setRange(
      16 + mobiHeaderLength,
      16 + mobiHeaderLength + titleBytes.length,
      titleBytes,
    );
  const records = 2;
  const listEnd = 78 + records * 8 + 2;
  final header = ByteData(listEnd);
  for (var i = 0; i < title.length && i < 31; i++) {
    header.setUint8(i, title.codeUnitAt(i));
  }
  for (var i = 0; i < 8; i++) {
    header.setUint8(60 + i, 'BOOKMOBI'.codeUnitAt(i));
  }
  header
    ..setUint16(76, records)
    ..setUint32(78, listEnd)
    ..setUint32(78 + 8, listEnd + record0.length);
  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(record0)
        ..add(text))
      .toBytes();
}

/// A hostile MOBI 6: the loose markup a MOBI can carry, every construct
/// with a marker.
Uint8List hostileMobi(String canary) => mobiOf(
  '<html><head><script>EVIL_HEAD()</script>'
  '<link rel=stylesheet href=https://tracker.example/EVIL.css>'
  '<meta http-equiv=refresh content="0;url=https://EVIL_META/"></head><body>'
  '<h1 onclick=EVIL_H1()>Mobi Chapter</h1>'
  '<p>Visible mobi text.</p>'
  '<SCRIPT type=text/javascript>if (a<b) EVIL_SCRIPT()</SCRIPT>'
  '<p onclick=EVIL_ONCLICK() style="background:url(https://tracker.example/EVIL_BG)">'
  'Visible handler text.</p>'
  '<p><a href=javascript:EVIL_JS()>js link</a> '
  '<a href="https://example.org/mobi">web link</a> '
  '<a href=file://$canary>file link</a> '
  '<a href=golpo://settings>custom link</a></p>'
  '<img src=https://tracker.example/EVIL_PIXEL.gif alt=EVIL_ALT>'
  '<img src=//tracker.example/EVIL_REL.gif>'
  '<img src=file://$canary>'
  '<img src=../../canary.png>'
  '<iframe src=https://EVIL_IFRAME.example/>EVIL_IFRAME</iframe>'
  '<object data=EVIL.swf>EVIL_OBJECT</object><embed src=EVIL.swf>'
  '<form action=https://EVIL_FORM.example/><input value=EVIL_INPUT></form>'
  '<svg><script>EVIL_SVG</script><foreignObject>EVIL_FO</foreignObject>'
  '<image href=https://tracker.example/EVIL_SVGIMG.png /></svg>'
  '<audio src=https://tracker.example/EVIL.mp3>EVIL_AUDIO</audio>'
  '<mbp:pagebreak/><h1>Second</h1><p>Second chapter \u202Etxt.exe text.</p>'
  '</body></html>',
);

/// A hostile TXT: markup, addresses and control characters are only text.
Uint8List hostileTxt(String canary) => Uint8List.fromList(
  utf8.encode(
    'CHAPTER I.\n\n'
    'Visible text <script>EVIL_SCRIPT()</script> and '
    '<img src="https://tracker.example/EVIL.gif"> and '
    '<a href="javascript:EVIL()">link</a>.\n\n'
    'See https://tracker.example/EVIL_URL and file://$canary and '
    '../../canary.png and javascript:alert(1).\n\n'
    'Bidi \u202Etxt.exe\u202C and zero width \u200B text, bell \u0007.\n\n'
    '${List.filled(40, 'Some words of the first chapter go here.').join(' ')}\n\n'
    'CHAPTER II.\n\n'
    '${'W' * 20000}\n\n'
    '${List.filled(40, 'Some words of the second chapter go here.').join(' ')}\n',
  ),
);

/// The state of the "Offline reading makes no requests" scenario.
final class SecurityScenario {
  NetworkRecorder? recorder;
  int chapterCount = 0;
  int chaptersRead = 0;
}

SecurityScenario? _scenario;

/// The scenario of this test (a fresh one per test).
SecurityScenario get securityScenario {
  if (_scenario == null) addTearDown(() => _scenario = null);
  return _scenario ??= SecurityScenario();
}

/// Converts the hostile EPUB with the production converter, opens it in the
/// reader and reads it: every chapter shown and scrolled through.
Future<void> readHostileBookInTextTab(WidgetTester tester) async {
  final scenario = securityScenario;
  final recorder = scenario.recorder ?? NetworkRecorder();
  final book = (await tester.runAsync(() async {
    final folder = await hostileFolder();
    return convertHostileBook(
      folder.root,
      'Hostile.epub',
      hostileEpub(folder.canary),
      recorder: recorder,
    );
  }))!;
  addTearDown(() => book.root.deleteSync(recursive: true));
  if (book.result is! TextPrepared) {
    throw StateError('the hostile book was refused: ${book.result}');
  }
  final rig = ReaderRig(
    FakeReaderSource(book.chapters, imageDirectory: book.chaptersDirectory),
  );
  await rig.pump(tester);
  scenario.chapterCount = book.chapters.length;
  for (var c = 0; c < book.chapters.length; c++) {
    await rig.controller.jumpTo(TextLocation(chapterIndex: c));
    await rig.settle(tester);
    for (var i = 0; i < 3; i++) {
      await rig.scrollBy(tester, -600);
    }
    if (rig.source.loads.contains(c)) scenario.chaptersRead++;
  }
}
