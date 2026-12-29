// The registered converters end to end (add-companion-texts task 2.10;
// design D2, D5, D7): every format goes through the REAL ingest pipeline and
// the production converter registry over a real temporary storage root, with
// generated fixtures; the chapter cache is built at link time with progress,
// and rebuilt from the stored original when it is missing, corrupt or built
// by another converter or cache format.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/epub_convert_support.dart' show epubWithChapters;
import '../support/mobi_fixtures.dart';

late CompanionLinkWorld _w;

Uint8List _png(int w, int h) {
  final image = img.Image(width: w, height: h, numChannels: 4)
    ..clear(img.ColorRgba8(10, 120, 200, 255));
  return img.encodePng(image);
}

String _page(String body, {String head = ''}) =>
    '<?xml version="1.0" encoding="utf-8"?>'
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops"><head><title>t</title>'
    '$head</head><body>$body</body></html>';

String _paragraphs(String topic, int n) => [
  for (var i = 1; i <= n; i++)
    '<p>Paragraph $i tells of $topic, the boats and the long grey evening '
        'by the water.</p>',
].join();

/// An EPUB with [chapters] chapters, a style sheet, an image, a footnote and
/// one link to a missing target.
Uint8List _epub({int chapters = 6}) => epubWithChapters(
  {
    for (var i = 1; i <= chapters; i++)
      'c$i': _page(
        '<h1>Chapter $i</h1>${_paragraphs('chapter $i', 3)}'
        '${i == 1 ? '<p class="centred">Centred<a epub:type="noteref" '
                  'href="c2.xhtml#n1">1</a> and <a href="c1.xhtml#nowhere">'
                  'broken</a></p><p><img src="art.png" alt="Harbour"/></p>' : ''}'
        '${i == 2 ? '<aside epub:type="footnote" id="n1"><p>A note.</p>'
                  '</aside>' : ''}',
        head: '<link rel="stylesheet" href="style.css"/>',
      ),
  },
  images: {'art.png': _png(40, 30)},
  stylesheets: {'style.css': '.centred { text-align: center; }'},
);

Uint8List _mobi6() => buildMobi(
  html:
      '<html><head><guide></guide></head><body>'
      '<mbp:pagebreak/><h2>CHAPTER I.</h2>${_paragraphs('one', 3)}'
      '<img recindex="00001"/>'
      '<mbp:pagebreak/><h2>CHAPTER II.</h2>${_paragraphs('two', 3)}'
      '<mbp:pagebreak/><h2>CHAPTER III.</h2>${_paragraphs('three', 3)}'
      '</body></html>',
  title: 'Harbour Lights',
  images: [_png(20, 20)],
);

Uint8List _kf8() => buildMobi(
  kf8: buildKf8Content(
    files: [
      _page('<h2>Chapter 1. Arrival</h2>${_paragraphs('arrival', 4)}'),
      _page('<h2>Chapter 2. The Storm</h2>${_paragraphs('storm', 4)}'),
    ],
  ),
  kf8Only: true,
  title: 'The Harbour Book',
);

Uint8List _txt() => Uint8List.fromList(
  utf8.encode(
    [
      for (var c = 1; c <= 3; c++)
        'CHAPTER $c\n\n${[for (var p = 0; p < 4; p++) 'Paragraph $p of '
              'chapter $c, written plainly for the test.'].join('\n\n')}\n\n',
    ].join(),
  ),
);

/// One book linked with progress collected.
final class _Linked {
  _Linked(this.bookId, this.outcome, this.fractions, this.stages);

  final String bookId;
  final CompanionLinkOutcome outcome;
  final List<double> fractions;
  final List<TextIngestStage> stages;

  CompanionLinked get linked => outcome as CompanionLinked;

  String get textId => linked.link.id;
}

var _bookNumber = 0;

Future<_Linked> _link(
  String name,
  List<int> bytes, {
  ImportCancelToken? cancel,
  bool Function(TextIngestProgress)? cancelWhen,
}) async {
  final bookId = await _w.addBook('Book ${_bookNumber++}');
  final source = await _w.pick(name, bytes);
  final token = cancel ?? ImportCancelToken();
  final task = _w.service.link(source, bookId: bookId, cancelToken: token);
  final fractions = <double>[];
  final stages = <TextIngestStage>[];
  task.events.listen((e) {
    if (e is! TextIngestProgressed) return;
    stages.add(e.progress.stage);
    final f = e.progress.fraction;
    if (e.progress.stage == TextIngestStage.converting && f != null) {
      fractions.add(f);
    }
    if (cancelWhen?.call(e.progress) ?? false) token.cancel();
  });
  return _Linked(bookId, await task.outcome, fractions, stages);
}

String _cacheDir(String textId) => '${_w.textsDirectory}/$textId/chapters';

int _bytesBelow(String dir) => [
  for (final e in Directory(dir).listSync(recursive: true))
    if (e is File) e.lengthSync(),
].fold(0, (a, b) => a + b);

void _expectMonotonic(List<double> f) {
  for (var i = 1; i < f.length; i++) {
    expect(f[i], greaterThanOrEqualTo(f[i - 1]), reason: 'at $i of $f');
  }
}

Future<void> _expectNothingLeft() async {
  expect(await _w.allTextRows(), isEmpty);
  expect(_w.stagingEmpty, isTrue, reason: 'staging is not empty');
  expect(_w.filesBelow(_w.textsDirectory), isEmpty);
}

void main() {
  setUp(
    () => _w = CompanionLinkWorld.create(
      realConverter: productionTextConverter(),
    ),
  );
  tearDown(() => _w.dispose());

  group('each format through the real pipeline', () {
    test('EPUB with an image, CSS and a footnote', () async {
      final l = await _link('book.epub', _epub());
      expect(l.outcome, isA<CompanionLinked>(), reason: '${l.outcome}');
      final link = l.linked.link;
      expect(link.format, TextFormat.epub);
      expect(link.convertedVersion, epubConverterVersion);
      expect(link.title, 'Chapters');
      final opened = await _w.newOpener().open(l.textId);
      expect(opened, isA<CompanionTextOpened>());
      final text = (opened as CompanionTextOpened).text;
      expect(text.rebuilt, isFalse);
      expect(text.manifest.chapters, hasLength(6));
      final first = (await text.loadChapter(0))!;
      final image = first.blocks.whereType<TextImageBlock>().single;
      expect(File(text.imageFile(image.path)!).existsSync(), isTrue);
      expect(image.width, 40);
      // The footnote reference resolved; the broken link is plain text and
      // counted.
      expect(
        first.blocks.expand((b) => [b.plainText]).join(),
        contains('broken'),
      );
      expect(l.linked.notes.brokenLinks, 1);
      expect(l.linked.notes.droppedImages, 0);
      _expectMonotonic(l.fractions);
      expect(l.fractions.last, 1);
      expect(l.fractions.where((f) => f >= 1), hasLength(1));
    });

    test('cache bytes include chapters and images', () async {
      const fs = IoImportFileSystem();
      final pipeline = TextIngestPipeline(
        fileSystem: fs,
        storageRoot: FixedStorageRoot(_w.storage),
        worker: InProcessTextIngestWorker(
          fileSystem: fs,
          inflater: createIoZipInflater,
          converter: productionTextConverter(),
        ),
      );
      final source = await _w.pick('b.epub', _epub());
      IngestedText? text;
      final outcome = await pipeline.ingest(source, onCommit: (t) => text = t);
      expect(outcome, isA<TextIngestSucceeded>(), reason: '$outcome');
      final dir = _cacheDir(text!.textId);
      expect(Directory('$dir/img').listSync(), isNotEmpty);
      expect(text!.cacheBytes, _bytesBelow(dir));
      expect(text!.cacheBytes, greaterThan(0));
    });

    test('MOBI 6', () async {
      final l = await _link('book.mobi', _mobi6());
      expect(l.outcome, isA<CompanionLinked>(), reason: '${l.outcome}');
      expect(l.linked.link.convertedVersion, mobiConverterVersion);
      final text =
          (await _w.newOpener().open(l.textId) as CompanionTextOpened).text;
      expect(
        [for (final c in text.manifest.chapters) c.title],
        ['CHAPTER I.', 'CHAPTER II.', 'CHAPTER III.'],
      );
      final chapter = (await text.loadChapter(0))!;
      final image = chapter.blocks.whereType<TextImageBlock>().single;
      expect(File(text.imageFile(image.path)!).existsSync(), isTrue);
      _expectMonotonic(l.fractions);
      expect(l.fractions.last, 1);
    });

    test('KF8', () async {
      final l = await _link('book.azw3', _kf8());
      expect(l.outcome, isA<CompanionLinked>(), reason: '${l.outcome}');
      final text =
          (await _w.newOpener().open(l.textId) as CompanionTextOpened).text;
      expect(text.manifest.chapters, hasLength(2));
      expect(l.linked.link.title, 'The Harbour Book');
    });

    test('TXT', () async {
      final l = await _link('book.txt', _txt());
      expect(l.outcome, isA<CompanionLinked>(), reason: '${l.outcome}');
      expect(l.linked.link.convertedVersion, txtConverterVersion);
      final text =
          (await _w.newOpener().open(l.textId) as CompanionTextOpened).text;
      expect(text.manifest.chapters, hasLength(3));
    });

    test('a structurally broken MOBI is refused at link time', () async {
      // Passes the compression and encoding check, fails when the text is
      // decompressed: the text records are cut off.
      final good = _mobi6();
      final broken = Uint8List.fromList(good.sublist(0, good.length ~/ 2));
      final l = await _link('book.mobi', broken);
      expect(l.outcome, isA<CompanionLinkNotStored>(), reason: '${l.outcome}');
      final ingest = (l.outcome as CompanionLinkNotStored).ingest;
      expect(ingest, isA<TextIngestRefused>(), reason: '$ingest');
      // Past the link-time compression and encoding check: the real converter
      // finds the damage, so it surfaces now and not when the user opens it.
      expect((ingest as TextIngestRefused).stage, TextIngestStage.converting);
      expect(ingest.reason, TextRefusal.corrupt);
      expect(ingest.message, TextRefusal.corrupt.message);
      await _expectNothingLeft();
      expect(l.fractions.where((f) => f >= 1), isEmpty);
    });
  });

  group('cancel leaves nothing', () {
    for (final threshold in [0.0, 0.1, 0.6, 0.95]) {
      test('an EPUB cancelled at converting fraction $threshold', () async {
        final token = ImportCancelToken();
        final l = await _link(
          'book.epub',
          _epub(),
          cancel: token,
          cancelWhen: (p) =>
              p.stage == TextIngestStage.converting &&
              (p.fraction ?? -1) >= threshold,
        );
        expect(
          l.outcome,
          isA<CompanionLinkNotStored>(),
          reason: '${l.outcome}',
        );
        expect(
          (l.outcome as CompanionLinkNotStored).ingest,
          isA<TextIngestCancelled>(),
        );
        await _expectNothingLeft();
        // A cancel that arrives after the conversion finished still wins
        // before the commit; only an earlier one proves "1 only on success".
        if (threshold < 0.9) {
          expect(l.fractions.where((f) => f >= 1), isEmpty);
        }
      });
    }

    test('a MOBI cancelled while converting', () async {
      final l = await _link(
        'book.mobi',
        _mobi6(),
        cancelWhen: (p) =>
            p.stage == TextIngestStage.converting && (p.fraction ?? -1) >= 0.05,
      );
      expect(
        (l.outcome as CompanionLinkNotStored).ingest,
        isA<TextIngestCancelled>(),
      );
      await _expectNothingLeft();
    });
  });

  group('rebuild', () {
    late CompanionTextOpener opener;

    Future<_Linked> linked() async {
      opener = _w.newOpener();
      return _link('book.epub', _epub());
    }

    Future<TextManifest> manifestOf(String textId) async {
      final o = await opener.open(textId);
      return (o as CompanionTextOpened).text.manifest;
    }

    test('after the cache directory is deleted', () async {
      final l = await linked();
      final before = await manifestOf(l.textId);
      Directory(_cacheDir(l.textId)).deleteSync(recursive: true);
      final progress = <double>[];
      final o = await opener.open(
        l.textId,
        onRebuildProgress: (p) {
          if (p.fraction != null) progress.add(p.fraction!);
        },
      );
      final text = (o as CompanionTextOpened).text;
      expect(text.rebuilt, isTrue);
      expect(text.manifest, before);
      _expectMonotonic(progress);
      expect(progress, isNotEmpty);
      expect(progress.last, 1);
      expect(_w.stagingEmpty, isTrue);
      final image = (await text.loadChapter(0))!.blocks
          .whereType<TextImageBlock>()
          .single;
      expect(File(text.imageFile(image.path)!).existsSync(), isTrue);
    });

    test('after a chapter file is corrupted', () async {
      final l = await linked();
      final text = (await opener.open(l.textId) as CompanionTextOpened).text;
      final good = (await text.loadChapter(1))!;
      File('${_cacheDir(l.textId)}/1.json').writeAsStringSync('{not json');
      final again = (await opener.open(l.textId) as CompanionTextOpened).text;
      expect(again.rebuilt, isFalse, reason: 'only the manifest is read');
      expect(await again.loadChapter(1), good);
      expect(await again.loadChapter(2), isNotNull);
    });

    test('after a converter version bump', () async {
      final l = await linked();
      final file = File('${_cacheDir(l.textId)}/manifest.json');
      file.writeAsStringSync(
        file.readAsStringSync().replaceFirst(
          RegExp('"converterVersion":\\d+'),
          '"converterVersion":${epubConverterVersion - 1}',
        ),
      );
      final text = (await opener.open(l.textId) as CompanionTextOpened).text;
      expect(text.rebuilt, isTrue);
      expect(text.manifest.converterVersion, epubConverterVersion);
    });

    test('after a cache format bump', () async {
      final l = await linked();
      final file = File('${_cacheDir(l.textId)}/manifest.json');
      file.writeAsStringSync(
        file.readAsStringSync().replaceFirst(
          '"format":$textCacheFormat',
          '"format":99',
        ),
      );
      final text = (await opener.open(l.textId) as CompanionTextOpened).text;
      expect(text.rebuilt, isTrue);
      expect(text.manifest.chapters, hasLength(6));
    });

    test('updates the stored converter version', () async {
      final l = await linked();
      await (_w.db.update(_w.db.companionTexts))
          .write(const CompanionTextsCompanion(convertedVersion: Value(0)));
      Directory(_cacheDir(l.textId)).deleteSync(recursive: true);
      await opener.open(l.textId);
      final row = (await _w.allTextRows()).single;
      expect(row.convertedVersion, epubConverterVersion);
    });

    test('two readers share one rebuild', () async {
      final l = await linked();
      Directory(_cacheDir(l.textId)).deleteSync(recursive: true);
      final before = _w.worker.prepares;
      final both = await Future.wait([
        opener.open(l.textId),
        opener.open(l.textId),
      ]);
      expect(_w.worker.prepares, before + 1);
      for (final o in both) {
        expect(
          o,
          isA<CompanionTextOpened>(),
          reason: '$o ${o is CompanionTextOpenFailed ? o.outcome : ''}',
        );
      }
      expect(opener.isRebuilding(l.textId), isFalse);
    });

    test('a reader that joins late is told how far the rebuild is', () async {
      final l = await linked();
      Directory(_cacheDir(l.textId)).deleteSync(recursive: true);
      // The converter is done and says no more; the rebuild is not over.
      final converted = Completer<void>();
      final goOn = Completer<void>();
      _w.worker.afterPrepare = () {
        converted.complete();
        return goOn.future;
      };
      addTearDown(() => _w.worker.afterPrepare = null);
      final first = opener.open(l.textId);
      await converted.future;
      final told = Completer<void>();
      final second = opener.open(
        l.textId,
        onRebuildProgress: (_) => told.isCompleted ? null : told.complete(),
      );
      await told.future.timeout(const Duration(seconds: 5));
      goOn.complete();
      expect(await first, isA<CompanionTextOpened>());
      expect(await second, isA<CompanionTextOpened>());
    });

    test('a missing original with a missing cache is file-missing', () async {
      final l = await linked();
      Directory(_cacheDir(l.textId)).deleteSync(recursive: true);
      File('${_w.textsDirectory}/${l.textId}/original.epub').deleteSync();
      final o = await opener.open(l.textId);
      expect(o, isA<CompanionTextFileMissing>(), reason: '$o');
      expect(
        await _w.service.isFileMissing((o as CompanionTextFileMissing).text),
        isTrue,
      );
    });

    test('a missing original with an intact cache still opens', () async {
      final l = await linked();
      File('${_w.textsDirectory}/${l.textId}/original.epub').deleteSync();
      expect(await opener.open(l.textId), isA<CompanionTextOpened>());
    });

    test('an unknown text id', () async {
      opener = _w.newOpener();
      expect(await opener.open('nope'), isA<CompanionTextNotFound>());
    });

    test('a damaged original is refused and leaves the old cache', () async {
      final l = await linked();
      final cache = _cacheDir(l.textId);
      File('$cache/manifest.json').deleteSync();
      File('${_w.textsDirectory}/${l.textId}/original.epub')
          .writeAsBytesSync(_epub().sublist(0, 20));
      final o = await opener.open(l.textId);
      expect(o, isA<CompanionTextOpenFailed>(), reason: '$o');
      expect((o as CompanionTextOpenFailed).outcome, isA<TextRebuildRefused>());
      expect(_w.stagingEmpty, isTrue);
    });

    test('the reading position stays valid after a rebuild', () async {
      final l = await linked();
      final store = ReadingPositionStore(database: _w.db);
      await store.write(
        l.bookId,
        l.textId,
        const TextLocation(chapterIndex: 40, blockIndex: 900, charOffset: 5),
      );
      Directory(_cacheDir(l.textId)).deleteSync(recursive: true);
      final text = (await opener.open(l.textId) as CompanionTextOpened).text;
      final place = await store.restore(
        l.bookId,
        l.textId,
        manifest: text.manifest,
        loadChapter: text.loadChapter,
      );
      expect(place.chapterIndex, text.manifest.chapters.length - 1);
      final last = (await text.loadChapter(place.chapterIndex))!;
      expect(place.blockIndex, last.blocks.length - 1);
    });
  });

  group('deleting removes the cache', () {
    test('unlink with delete removes chapters and images', () async {
      final l = await _link('book.epub', _epub());
      expect(Directory('${_cacheDir(l.textId)}/img').existsSync(), isTrue);
      await _w.service.unlink(l.bookId, choice: UnlinkChoice.deleteFile);
      expect(
        Directory('${_w.textsDirectory}/${l.textId}').existsSync(),
        isFalse,
      );
    });

    test(
      'replacing keeps the old text, deleting it removes its cache',
      () async {
        final l = await _link('book.epub', _epub());
        final source = await _w.pick('new.txt', _txt());
        final replaced = await _w.service
            .link(source, bookId: l.bookId, replace: true)
            .outcome;
        expect(replaced, isA<CompanionLinked>(), reason: '$replaced');
        expect(await _w.service.deleteUnlinkedText(l.textId), isTrue);
        expect(
          Directory('${_w.textsDirectory}/${l.textId}').existsSync(),
          isFalse,
        );
      },
    );
  });
}
