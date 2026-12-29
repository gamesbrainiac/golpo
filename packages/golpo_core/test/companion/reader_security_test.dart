// The converter half of the reader security tests (add-companion-texts task
// 2.20; spec "Ebook content is never executed or fetched"; design D2, D4,
// D15). The production ingest stages and converters run here on the test
// isolate, the code the ingest isolate runs, with every HTTP client, socket
// and server socket refused and counted; and a scan of the code that the
// isolate entry point reaches proves it has nothing that could fetch and
// installs nothing that could change that.
@Tags(['security'])
@Timeout(Duration(seconds: 60))
library;

import 'dart:io';
import 'dart:isolate';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart'
    show IoImportFileSystem, createIoZipInflater;
import 'package:test/test.dart';

import '../support/epub_convert_support.dart' show epubWithChapters;
import '../support/mobi_fixtures.dart' show buildKf8Content, buildMobi;
import '../support/text_reader_fixtures.dart';

/// Refuses and counts every attempt to reach the network, and records every
/// path turned into a File, Directory or Link.
final class _Recorder {
  final attempts = <String>[];
  final paths = <String>[];

  Future<T> run<T>(Future<T> Function() body) =>
      HttpOverrides.runWithHttpOverrides(
        () => IOOverrides.runWithIOOverrides(body, _Io(this)),
        _Http(this),
      );
}

final class _Http extends HttpOverrides {
  _Http(this._r);
  final _Recorder _r;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    _r.attempts.add('http');
    throw StateError('an HTTP client was created');
  }
}

final class _Io extends IOOverrides {
  _Io(this._r);
  final _Recorder _r;

  Never _refuse(String what) {
    _r.attempts.add(what);
    throw StateError('network: $what');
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
    _r.paths.add(path);
    return super.createFile(path);
  }

  @override
  Directory createDirectory(String path) {
    _r.paths.add(path);
    return super.createDirectory(path);
  }

  @override
  Link createLink(String path) {
    _r.paths.add(path);
    return super.createLink(path);
  }
}

/// A chapter naming remote and escaping resources of every kind.
String _networkChapter(String canary) =>
    '<?xml version="1.0" encoding="UTF-8"?>'
    '<!DOCTYPE html SYSTEM "https://tracker.example/remote.dtd">'
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:xlink="http://www.w3.org/1999/xlink"><head>'
    '<link rel="stylesheet" href="https://tracker.example/a.css"/>'
    '<link rel="stylesheet" href="//tracker.example/b.css"/>'
    '<link rel="prefetch" href="https://tracker.example/next"/>'
    '<link rel="stylesheet" href="s.css"/>'
    '<style>@import url(https://tracker.example/c.css);'
    '@font-face{font-family:F;src:url(https://tracker.example/f.woff2)}'
    'p{background:url(https://tracker.example/bg.png)}</style>'
    '</head><body><p>Visible text.</p>'
    '<img src="http://tracker.example/a.gif"/>'
    '<img src="https://tracker.example/pixel.gif"/>'
    '<img src="//tracker.example/c.gif"/>'
    '<img src="ftp://tracker.example/d.gif"/>'
    '<img src="../../canary.png"/><img src="$canary"/>'
    '<img src="file://$canary"/>'
    '<audio src="https://tracker.example/a.mp3" autoplay="autoplay"/>'
    '<video src="https://tracker.example/v.mp4" poster="https://tracker.example/p.png"/>'
    '<svg xmlns="http://www.w3.org/2000/svg">'
    '<image href="https://tracker.example/s.png"/>'
    '<image xlink:href="https://tracker.example/x.png"/></svg>'
    '<iframe src="https://tracker.example/frame"/>'
    '<object data="https://tracker.example/o.swf"/>'
    '<embed src="https://tracker.example/e.swf"/>'
    '<script src="https://tracker.example/s.js"/>'
    '<p style="background:url(https://tracker.example/inline.png)">'
    'More visible text.</p></body></html>';

const _sheet =
    '@import "https://tracker.example/i.css";'
    '@font-face{font-family:G;src:url(//tracker.example/g.woff)}'
    'p{list-style-image:url(https://tracker.example/l.png);font-style:italic}';

const _hostileTxt =
    'CHAPTER I.\n\n'
    'See https://tracker.example/x and <img src="https://tracker.example/y">.'
    '\n\n<script>fetch("https://tracker.example/z")</script>\n';

const _hostileMobiHtml =
    '<html><head><link rel=stylesheet href=https://tracker.example/m.css>'
    '</head><body><h1>One</h1><p>Visible mobi text.</p>'
    '<img src=https://tracker.example/m.gif><img src=//tracker.example/n.gif>'
    '<iframe src=https://tracker.example/f></iframe>'
    '<script src=https://tracker.example/s.js></script>'
    '<a href="https://example.org/ok">ok</a></body></html>';

/// A KF8 book: its own style sheet flow and its markup name remote resources.
List<int> _hostileKf8() => buildMobi(
  kf8: buildKf8Content(
    files: [
      '<html xmlns="http://www.w3.org/1999/xhtml"><head>'
          '<link rel="stylesheet" href="https://tracker.example/k.css"/>'
          '<link rel="stylesheet" type="text/css" '
          'href="kindle:flow:0001?mime=text/css"/>'
          '<script src="https://tracker.example/k.js"></script></head>'
          '<body><h1>One</h1>{{frag}}<p>Visible KF8 text.</p>'
          '<img src="https://tracker.example/k.gif"/>'
          '<iframe src="https://tracker.example/k"></iframe>'
          '<a href="https://example.org/ok">ok</a></body></html>',
    ],
    flows: const [_sheet],
  ),
  kf8Only: true,
);

void main() {
  late Directory root;
  late String canary;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('golpo-txt220-core-');
    canary = '${root.path}/canary.png';
    await File(canary).writeAsBytes(tinyPng);
  });
  tearDown(() => root.delete(recursive: true));

  /// Runs the worker stages with the production converter on this isolate,
  /// recorded.
  Future<(TextPrepareResult, _Recorder, String, String)> prepare(
    String name,
    List<int> bytes,
  ) async {
    final rec = _Recorder();
    final source = '${root.path}/picked/$name';
    final staging = '${root.path}/staging-$name';
    await File(source).create(recursive: true);
    await File(source).writeAsBytes(bytes);
    final result = await rec.run(() async {
      return runTextPrepareJob(
        TextPrepareJob(
          source: TextFileSource(
            path: source,
            sizeBytes: bytes.length,
            displayName: name,
          ),
          stagingDirectory: staging,
        ),
        fileSystem: const IoImportFileSystem(),
        inflater: createIoZipInflater,
        converter: productionTextConverter(),
        isCancelled: () => false,
      );
    });
    return (result, rec, source, staging);
  }

  test('the recorder refuses and counts an HTTP client and a socket', () async {
    final rec = _Recorder();
    await rec.run(() async {
      expect(HttpClient.new, throwsStateError);
      expect(() => Socket.connect('example.org', 80), throwsStateError);
      File('${root.path}/seen');
    });
    expect(rec.attempts, ['http', 'socket example.org:80']);
    expect(rec.paths, ['${root.path}/seen']);
  });

  group('the production converter on the test isolate', () {
    final books = <String, List<int> Function(String canary)>{
      'scripted.epub': (_) => scriptedEpub(),
      'sample.epub': (_) => sampleEpub3(),
      'network.epub': (c) => epubWithChapters(
        {'c1': _networkChapter(c)},
        images: {'ok.png': tinyPng},
        stylesheets: {'s.css': _sheet},
      ),
      'hostile.mobi': (_) => sampleMobi(html: _hostileMobiHtml),
      'hostile.azw3': (_) => _hostileKf8(),
      'hostile.txt': (_) => _hostileTxt.codeUnits,
    };
    for (final MapEntry(key: name, value: build) in books.entries) {
      test('$name converts with zero network attempts and opens nothing '
          'outside the book', () async {
        final (result, rec, source, staging) = await prepare(
          name,
          build(canary),
        );
        expect(result, isA<TextPrepared>(), reason: '$result');
        expect(rec.attempts, isEmpty);
        // The converter's file access went through the recorder.
        expect(rec.paths, contains(source));
        for (final p in rec.paths) {
          expect(
            // The staging folder is created with its parents.
            p == source || p.startsWith(staging) || staging.startsWith('$p/'),
            isTrue,
            reason: 'opened outside the book: $p',
          );
        }
        expect(rec.paths, isNot(contains(canary)));
      });
    }

    test('an external entity or remote DTD in the package is refused with '
        'zero network attempts', () async {
      final (result, rec, _, _) = await prepare(
        'entity.epub',
        epubWithChapters({
          'c1':
              '<?xml version="1.0"?><!DOCTYPE html ['
              '<!ENTITY web SYSTEM "https://tracker.example/e">'
              '<!ENTITY file SYSTEM "file://$canary">]>'
              '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
              '<p>&web;&file;</p></body></html>',
        }),
      );
      expect(result, isA<TextPrepareRefused>());
      expect(rec.attempts, isEmpty);
      expect(rec.paths, isNot(contains(canary)));
    });
  });

  group('the code the ingest isolate runs', () {
    final closure = _importClosure([
      'src/companion/ingest/io/isolate_text_ingest_worker.dart',
      'src/companion/ingest/text_converter_registry.dart',
      'src/companion/ingest/ingest_prepare.dart',
    ]);

    test('reaches only pure parsing packages', () {
      expect(closure.files.length, greaterThan(20));
      expect(
        // drift: the local database types some shared files name; it has
        // no network code.
        closure.packages.difference({
          'xml',
          'image',
          'crypto',
          'drift',
          'meta',
          'collection',
          'typed_data',
          'convert',
          'path',
        }),
        isEmpty,
        reason: 'packages: ${closure.packages}',
      );
      expect(
        closure.dartLibraries.difference({
          'dart:async',
          'dart:collection',
          'dart:convert',
          'dart:io',
          'dart:isolate',
          'dart:math',
          'dart:typed_data',
        }),
        isEmpty,
        reason: 'libraries: ${closure.dartLibraries}',
      );
    });

    test('names no network API and installs no zone or override', () {
      final network = RegExp(
        r'\b(HttpClient|HttpOverrides|IOOverrides|Socket|RawSocket|'
        r'SecureSocket|WebSocket|ServerSocket|InternetAddress|'
        r'NetworkInterface|HttpServer|runZoned|Zone\.current|'
        r'Process\.(run|start))\b',
      );
      for (final f in closure.files) {
        final source = File(f).readAsStringSync();
        final hit = network.firstMatch(source);
        expect(hit?.group(0), isNull, reason: '$f names ${hit?.group(0)}');
      }
    });
  });
}

/// Files of `golpo_core` reachable from [roots] (paths below its `lib`) by relative imports,
/// exports and parts, and the packages and `dart:` libraries they name.
({Set<String> files, Set<String> packages, Set<String> dartLibraries})
_importClosure(List<String> roots) {
  final files = <String>{};
  final packages = <String>{};
  final dartLibraries = <String>{};
  // The package's lib folder, wherever the tests run from.
  final lib = Isolate.resolvePackageUriSync(Uri.parse('package:golpo_core/'))!
      .toFilePath();
  final todo = [for (final r in roots) '$lib$r'];
  final directive = RegExp(
    r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );
  while (todo.isNotEmpty) {
    final path = File(todo.removeLast()).absolute.path;
    if (!files.add(path)) continue;
    final source = File(path).readAsStringSync();
    for (final m in directive.allMatches(source)) {
      final uri = m.group(1)!;
      if (uri.startsWith('dart:')) {
        dartLibraries.add(uri);
      } else if (uri.startsWith('package:golpo_core/')) {
        todo.add('$lib${uri.substring('package:golpo_core/'.length)}');
      } else if (uri.startsWith('package:')) {
        packages.add(uri.substring(8, uri.indexOf('/')));
      } else {
        todo.add(File(path).parent.uri.resolve(uri).toFilePath());
      }
    }
  }
  return (files: files, packages: packages, dartLibraries: dartLibraries);
}
