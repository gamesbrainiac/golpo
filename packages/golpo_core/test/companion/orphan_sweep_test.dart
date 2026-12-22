// Tests of the start-up sweep of text folders no row refers to (add-companion-texts
// task 1.27, owner decision 2026-12-21): an orphan folder goes, a committed or
// unlinked text stays, a running ingest stays, a failed delete leaves the
// library's PendingDelete/text-<id> marker that the next start retries, and
// a missing Texts/ is harmless.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';

late CompanionLinkWorld _w;

/// Fails every delete below `Texts/` while [failDeletes] is set.
final class _FlakyFs implements ImportFileSystem {
  _FlakyFs(this._inner);

  final ImportFileSystem _inner;
  var failDeletes = false;

  @override
  Future<ImportEntryInfo?> stat(String path) => _inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => _inner.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) => _inner.createWrite(path);

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      _inner.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) => _inner.rename(from, to);

  @override
  Future<void> delete(String path) async {
    if (failDeletes && path.contains('/Texts/')) {
      throw const ImportIoException(
        ImportIoErrorKind.other,
        'injected failure',
      );
    }
    return _inner.delete(path);
  }

  @override
  Future<List<String>> list(String path) => _inner.list(path);

  @override
  Future<String> resolveLinks(String path) => _inner.resolveLinks(path);
}

/// A pipeline and a service sharing that pipeline (its running ingests are
/// what the sweep must respect), over [fs].
({TextIngestPipeline pipeline, CompanionTextService service}) _rig(
  ImportFileSystem fs,
) {
  final pipeline = TextIngestPipeline(
    fileSystem: fs,
    storageRoot: FixedStorageRoot(_w.storage),
    worker: _w.worker,
  );
  final service = CompanionTextService(
    database: _w.db,
    pipeline: pipeline,
    fileSystem: fs,
    storageRoot: FixedStorageRoot(_w.storage),
  );
  return (pipeline: pipeline, service: service);
}

Directory _orphan(String name) {
  final dir = Directory('${_w.textsDirectory}/$name')
    ..createSync(recursive: true);
  File('${dir.path}/original.epub').writeAsStringSync('x');
  return dir;
}

Future<CompanionLinked> _link(String bookId) async {
  final source = await _w.pick(
    'sample-book.epub',
    _w.fixture('sample-book.epub'),
  );
  final outcome = await _w.service.link(source, bookId: bookId).outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  return outcome as CompanionLinked;
}

void main() {
  setUp(() => _w = CompanionLinkWorld.create());
  tearDown(() => _w.dispose());

  group('orphan sweep at start-up', () {
    test('removes a folder no row refers to, and leaves loose files', () async {
      _orphan('orphan-1');
      File('${_w.textsDirectory}/loose.txt').writeAsStringSync('x');

      await _w.service.start();

      expect(File('${_w.textsDirectory}/loose.txt').existsSync(), isTrue);
      expect(_w.textDirectories(), isEmpty);
    });

    test('keeps the folder of a committed linked text', () async {
      final book = await _w.addBook('Dracula');
      final linked = await _link(book);

      await _w.service.start();

      expect(_w.textDirectories(), [linked.link.id]);
      expect(await _w.service.linkOf(book), linked.link);
    });

    test(
      'keeps the folder of an unlinked text (its row has no book)',
      () async {
        final book = await _w.addBook('Dracula');
        final linked = await _link(book);
        await _w.service.unlink(book, choice: UnlinkChoice.keepFile);

        await _w.service.start();

        expect(_w.textDirectories(), [linked.link.id]);
        expect((await _w.service.unlinkedTexts()).map((t) => t.id), [
          linked.link.id,
        ]);
      },
    );

    test('keeps the folder and staging of an ingest still running', () async {
      const fs = IoImportFileSystem();
      final rig = _rig(fs);
      final committing = Completer<void>();
      final release = Completer<void>();
      final source = await _w.pick(
        'running.epub',
        _w.fixture('sample-book.epub'),
      );
      final task = rig.pipeline.start(
        source,
        onCommit: (text) async {
          committing.complete();
          await release.future;
        },
      );

      await committing.future;
      final stagingBefore = Directory(_w.stagingDirectory).listSync().length;
      final textsBefore = _w.textDirectories();
      expect(textsBefore, hasLength(1));

      await rig.service.start();

      expect(_w.textDirectories(), textsBefore);
      expect(Directory(_w.stagingDirectory).listSync().length, stagingBefore);
      release.complete();
      expect(await task.outcome, isA<TextIngestSucceeded>());
    });

    test(
      'a delete failure leaves a marker and the next start removes',
      () async {
        _orphan('stuck');
        final fs = _FlakyFs(const IoImportFileSystem());
        final service = _rig(fs).service;
        fs.failDeletes = true;

        await service.start();

        expect(_w.textDirectories(), ['stuck']);
        expect(
          File('${_w.storage}/PendingDelete/text-stuck').existsSync(),
          isTrue,
        );

        fs.failDeletes = false;
        await _w.service.start();

        expect(_w.textDirectories(), isEmpty);
        expect(
          File('${_w.storage}/PendingDelete/text-stuck').existsSync(),
          isFalse,
        );
      },
    );

    test('a symbolic link in Texts/ is never followed', () async {
      final outside = Directory('${_w.root}/outside')..createSync();
      File('${outside.path}/keep.txt').writeAsStringSync('x');
      Directory(_w.textsDirectory).createSync(recursive: true);
      Link('${_w.textsDirectory}/escape').createSync(outside.path);

      await _w.service.start();

      expect(File('${outside.path}/keep.txt').existsSync(), isTrue);
    });

    test('is safe when Texts/ does not exist', () async {
      expect(Directory(_w.textsDirectory).existsSync(), isFalse);

      await _w.service.start();

      expect(Directory(_w.textsDirectory).existsSync(), isFalse);
    });
  });
}
