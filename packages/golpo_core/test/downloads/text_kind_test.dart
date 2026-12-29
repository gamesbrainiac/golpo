@Timeout(Duration(seconds: 30))
library;

// The `text` download kind (add-companion-texts task 1.18): the real
// download manager, verifying finisher and registry, the real
// `TextHandoffHandler` over the real companion text service (temporary
// storage, in-memory library), and the fake transfer engine "downloading"
// by writing the part file.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import '../support/companion_link_world.dart';
import '../support/download_manager_rig.dart';
import '../support/drm_fixtures.dart';
import '../support/fake_range_server.dart';
import '../support/mobi_fixtures.dart';
import '../support/text_download_world.dart';

/// The real file system, but `stat` throws for the first [failures] calls.
final class _FlakyStat implements ImportFileSystem {
  _FlakyStat(this.failures);

  final ImportFileSystem _io = const IoImportFileSystem();
  int failures;

  @override
  Future<ImportEntryInfo?> stat(String path) async {
    if (failures > 0) {
      failures--;
      throw const FileSystemException('busy');
    }
    return _io.stat(path);
  }

  @override
  Future<List<String>> list(String path) => _io.list(path);

  @override
  Future<String> resolveLinks(String path) => _io.resolveLinks(path);

  @override
  Future<ChunkReader> openRead(String path) => _io.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) => _io.createWrite(path);

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      _io.createDirectory(path, recursive: recursive);

  @override
  Future<void> rename(String from, String to) => _io.rename(from, to);

  @override
  Future<void> delete(String path) => _io.delete(path);
}

List<int> _txt() =>
    utf8.encode('Chapter one.\n\n${'Some readable text. ' * 40}\n');

void main() {
  late CompanionLinkWorld probe;
  setUp(() => probe = CompanionLinkWorld.create());
  tearDown(() => probe.dispose());

  group('success', () {
    final formats =
        <
          String,
          ({List<int> Function() bytes, String mime, TextFormat format})
        >{
          'EPUB': (
            bytes: () => probe.fixture('sample-book.epub'),
            mime: 'application/epub+zip',
            format: TextFormat.epub,
          ),
          'MOBI': (
            bytes: () => palmDocBook('A short book. ' * 200),
            mime: 'application/x-mobipocket-ebook',
            format: TextFormat.mobi,
          ),
          'TXT': (bytes: _txt, mime: 'text/plain', format: TextFormat.txt),
        };
    for (final MapEntry(:key, :value) in formats.entries) {
      test('$key: finished, linked to the target book, staged file released, '
          'recorded as a plugin text', () async {
        final w = await TextDownloadWorld.create();
        final book = await w.book();
        final bytes = value.bytes();
        expect(
          await w.enqueue(book, w.descriptor(bytes, mime: value.mime)),
          isA<EnqueueAccepted>(),
        );
        await w.serve(bytes);

        final entry = await w.entry();
        expect(entry.kind, DownloadKind.text);
        expect(entry.targetBookId, book);
        expect(entry.state, DownloadEntryState.finished);
        final link = await w.texts.service.linkOf(book);
        expect(link, isNotNull);
        expect(link!.format, value.format);
        expect(link.sourceKind, TextSourceKind.plugin);
        expect(link.pluginId, textPlugin);
        expect(link.pluginItemId, 'g345');
        expect(await w.textRows(), 1);
        expect(w.filesLeft.where((p) => p.contains('/staged')), isEmpty);
        expect(w.rig.audiobooks.requests, isEmpty);
      });
    }

    test('a descriptor without a size: the real length is stored, then '
        'verified and linked', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      final sized = w.descriptor(bytes);
      final unsized = DownloadDescriptor(
        files: [
          DownloadFile(
            url: sized.files.single.url,
            sizeBytes: DownloadLimits.unknownFileSize,
            mimeType: 'application/epub+zip',
          ),
        ],
      );
      expect(await w.enqueue(book, unsized), isA<EnqueueAccepted>());
      final part = File(w.paths.partFile(w.rig.idOf(textTitle), 0));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(bytes);
      w.rig.engine.complete(
        w.rig.transferOf(textTitle, 0),
        bytes: bytes.length,
      );
      await w.rig.settle();

      expect((await w.entry()).state, DownloadEntryState.finished);
      expect((await w.texts.service.linkOf(book))!.format, TextFormat.epub);
    });

    test(
      'linking replaces another text of the book, which stays unlinked',
      () async {
        final w = await TextDownloadWorld.create();
        final book = await w.book();
        final old = await w.texts.pick('old.txt', _txt());
        await w.texts.service.link(old, bookId: book).outcome;
        final bytes = w.texts.fixture('sample-book.epub');
        await w.enqueue(book, w.descriptor(bytes));
        await w.serve(bytes);

        expect((await w.entry()).state, DownloadEntryState.finished);
        expect((await w.texts.service.linkOf(book))!.format, TextFormat.epub);
        expect(await w.texts.service.unlinkedTexts(), hasLength(1));
      },
    );
  });

  group('reused download policy', () {
    test('a checksum mismatch needs attention, nothing is ingested', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes, sha: '0' * 64));
      await w.serve(bytes);
      // The first mismatch discards the file and downloads it again.
      expect((await w.entry()).state, DownloadEntryState.active);
      await w.serve(bytes);

      final entry = await w.entry();
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(entry.stateReason, startsWith('verify-'));
      expect(w.swap.calls, 0, reason: 'the handler never saw the file');
      expect(await w.texts.service.linkOf(book), isNull);
      expect(await w.textRows(), 0);
      expect(w.texts.textDirectories(), isEmpty);
    });

    test('a descriptor about to expire is refreshed before the transfer, '
        'then the text is linked', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      w.rig.refreshSource.answer(w.descriptor(bytes, slug: 'fresh'));
      await w.enqueue(
        book,
        w.descriptor(
          bytes,
          expiresAt: w.rig.clock.now().add(const Duration(seconds: 30)),
        ),
      );
      expect(w.rig.refreshSource.calls, [w.rig.idOf(textTitle)]);
      expect(w.rig.engine.started.single.url.path, '/fresh');
      await w.serve(bytes);

      expect((await w.entry()).state, DownloadEntryState.finished);
      expect(await w.texts.service.linkOf(book), isNotNull);
    });

    test(
      'a refused link refreshes and resumes, then the text is linked',
      () async {
        final w = await TextDownloadWorld.create();
        final book = await w.book();
        final bytes = w.texts.fixture('sample-book.epub');
        await w.enqueue(book, w.descriptor(bytes));
        w.rig.refreshSource.answer(w.descriptor(bytes, slug: 'renewed'));
        w.rig.engine.fail(
          w.rig.transferOf(textTitle, 0),
          TransferFailureKind.linkRejected,
        );
        await w.rig.settle();
        expect(w.rig.engine.started.last.url.path, '/renewed');
        await w.serve(bytes);

        expect((await w.entry()).state, DownloadEntryState.finished);
        expect(await w.texts.service.linkOf(book), isNotNull);
      },
    );

    test('offline: the entry waits for the network and nothing is linked '
        'until the file is validated', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      w.rig.connectivity.kind = NetworkKind.offline;
      await w.enqueue(book, w.descriptor(bytes));
      await w.rig.settle();
      var entry = await w.entry();
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, WaitingReason.network.code);
      expect(await w.texts.service.linkOf(book), isNull);

      w.rig.connectivity.kind = NetworkKind.wifi;
      await w.rig.settle();
      expect(w.rig.engine.running, isNotEmpty);
      await w.serve(bytes);
      entry = await w.entry();
      expect(entry.state, DownloadEntryState.finished);
      expect(await w.texts.service.linkOf(book), isNotNull);
    });

    test('a descriptor of more than one file is refused at enqueue', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final two = DownloadDescriptor(
        files: [
          for (final n in ['a', 'b'])
            DownloadFile(
              url: Uri.https(rigFileHost, '/$n'),
              sizeBytes: 10,
              mimeType: 'text/plain',
            ),
        ],
      );
      final outcome = await w.enqueue(book, two);
      expect(outcome, isA<EnqueueRejected>());
      expect(
        (outcome as EnqueueRejected).violation,
        DownloadLimitViolation.textNeedsOneFile,
      );
      expect(await w.rig.store.queue(), isEmpty);
    });
  });

  group('the plugin is removed', () {
    test('mid-transfer: the entry is cancelled, partial files are deleted and '
        'the book stays unlinked', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      final id = w.rig.idOf(textTitle);
      final part = File(w.paths.partFile(id, 0));
      await part.parent.create(recursive: true);
      await part.writeAsBytes(bytes.take(100).toList());

      for (final e in await w.rig.store.queue()) {
        if (e.pluginId == textPlugin) {
          expect(await w.rig.manager.cancel(e.id), isA<ControlDone>());
        }
      }
      await w.rig.settle();

      expect(await w.rig.store.queue(), isEmpty);
      expect(part.existsSync(), isFalse);
      expect(Directory(w.paths.entryDirectory(id)).existsSync(), isFalse);
      expect(await w.texts.service.linkOf(book), isNull);
      expect(w.swap.calls, 0);
    });
  });

  group('refusals', () {
    Future<(TextDownloadWorld, String, DownloadEntry)> refused(
      List<int> bytes, {
      String mime = 'application/epub+zip',
    }) async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      await w.enqueue(book, w.descriptor(bytes, mime: mime));
      await w.serve(bytes);
      return (w, book, await w.entry());
    }

    void expectRemoveOnly(DownloadEntry e, String code) {
      expect(e.state, DownloadEntryState.needsAttention);
      expect(e.stateReason, code);
      expect(e.attentionFix, textRemoveFix);
    }

    test(
      'DRM: a plain code with Remove, no retry loop, nothing linked',
      () async {
        final (w, book, e) = await refused(epubWithEncryptionXml(adeptXml()));
        expectRemoveOnly(e, textDrmCode);
        expect(w.waits, isEmpty);
        expect(w.swap.calls, 1);
        expect(await w.texts.service.linkOf(book), isNull);
      },
      tags: 'security',
    );

    test('unsupported format', () async {
      final (_, _, e) = await refused([
        ...pngBytes,
        ...List.filled(600, 0),
      ], mime: 'image/png');
      expectRemoveOnly(e, textUnsupportedCode);
    });

    test(
      'a web page in place of the book leaves the good text linked',
      () async {
        final w = await TextDownloadWorld.create();
        final book = await w.book();
        final good = await w.texts.pick('good.txt', _txt());
        await w.texts.service.link(good, bookId: book).outcome;
        final before = (await w.texts.service.linkOf(book))!;
        final page = utf8.encode(
          '<!DOCTYPE html><html><body><p>Too many requests.</p></body></html>',
        );
        await w.enqueue(book, w.descriptor(page));
        await w.serve(page);

        expectRemoveOnly(await w.entry(), textUnsupportedCode);
        expect((await w.texts.service.linkOf(book))!.id, before.id);
        expect(await w.textRows(), 1);
      },
    );

    test('corrupt archive', () async {
      final bytes = [...probe.fixture('sample-book.epub').take(300)];
      final (_, _, e) = await refused(bytes);
      expect(e.state, DownloadEntryState.needsAttention);
      expect(e.attentionFix, textRemoveFix);
    });

    test('Remove cleans the staged file: no orphan', () async {
      final (w, _, e) = await refused(epubWithEncryptionXml(adeptXml()));
      expect(w.filesLeft, isNotEmpty);
      expect(await w.rig.manager.cancel(e.id), isA<ControlDone>());
      expect(w.filesLeft, isEmpty);
    }, tags: 'security');

    test('no space: the storage code with the free-space fix', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      w.texts.freeSpace.bytes = 1;
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      await w.serve(bytes);
      final e = await w.entry();
      expect(e.state, DownloadEntryState.needsAttention);
      expect(e.stateReason, handoffStorageFullCode);
      expect(e.attentionFix, handoffStorageFullFix);

      // Space comes back: Retry links the kept file without downloading.
      w.texts.freeSpace.bytes = null;
      expect(await w.rig.manager.retry(e.id), isA<ControlDone>());
      await w.rig.settle();
      expect((await w.entry()).state, DownloadEntryState.finished);
      expect(await w.texts.service.linkOf(book), isNotNull);
      expect(w.rig.engine.started, hasLength(1));
    });

    test(
      'the audiobook is deleted while the text downloads: the library '
      'removes the entry with its row, nothing is linked, no crash',
      () async {
        final w = await TextDownloadWorld.create();
        final book = await w.book();
        final bytes = w.texts.fixture('sample-book.epub');
        await w.enqueue(book, w.descriptor(bytes));
        await w.deleteBooks();
        expect(await w.rig.store.queue(), isEmpty);
        await w.finishFile(bytes);
        await w.rig.settle();

        expect(w.swap.calls, 0);
        expect(await w.textRows(), 0);
        expect(w.texts.textDirectories(), isEmpty);
      },
    );

    test('the audiobook is gone when the text is handed over: needs '
        'attention with Remove, no orphan', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      await w.texts.db.delete(w.texts.db.items).go();
      await w.serve(bytes);

      final e = await w.entry();
      expectRemoveOnly(e, textBookGoneCode);
      expect(await w.textRows(), 0);
      expect(w.texts.textDirectories(), isEmpty);
      expect(await w.rig.manager.cancel(e.id), isA<ControlDone>());
      expect(w.filesLeft, isEmpty);
    });

    test('an entry with no target book needs attention', () async {
      final w = await TextDownloadWorld.create();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(null, w.descriptor(bytes));
      await w.serve(bytes);
      expectRemoveOnly(await w.entry(), textBookGoneCode);
    });
  });

  group('transient failures', () {
    test('are retried with backoff, then the text is linked, nothing is '
        'downloaded again', () async {
      final w = await TextDownloadWorld.create(fileSystem: _FlakyStat(2));
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      await w.serve(bytes);

      expect(w.waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
      expect((await w.entry()).state, DownloadEntryState.finished);
      expect(await w.texts.service.linkOf(book), isNotNull);
      expect(w.rig.engine.started, hasLength(1));
    });

    test('past the cap the entry needs attention and keeps its file', () async {
      final w = await TextDownloadWorld.create(
        fileSystem: _FlakyStat(DownloadLimits.maxTransferRetries + 1),
      );
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      await w.serve(bytes);

      final e = await w.entry();
      expect(e.state, DownloadEntryState.needsAttention);
      expect(e.stateReason, DownloadManager.handoffFailed);
      expect(e.attentionFix, DownloadManager.retryFix);
      expect(w.waits, hasLength(DownloadLimits.maxTransferRetries));
    });
  });

  group('hand-off', () {
    test(
      'crash before confirmation: launch hands off again, linked once',
      () async {
        final w = await TextDownloadWorld.create();
        final book = await w.book();
        final bytes = w.texts.fixture('sample-book.epub');
        final real = w.swap.inner;
        final committed = Completer<void>();
        w.swap.inner = _DiesAfter(real, committed);
        await w.enqueue(book, w.descriptor(bytes));
        await w.finishFile(bytes);
        await committed.future;
        expect((await w.entry()).state, DownloadEntryState.active);
        expect(await w.textRows(), 1);

        await w.rig.kill();
        w.swap.inner = real;
        await w.rig.launch();
        await w.rig.settle();

        expect((await w.entry()).state, DownloadEntryState.finished);
        expect(await w.textRows(), 1, reason: 'linked once, not twice');
        expect(await w.texts.service.linkOf(book), isNotNull);
      },
    );

    test('a text already linked from the same entry is a success', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      await w.serve(bytes);
      final entry = await w.entry();
      final request = HandoffRequest(
        entry: entry,
        files: [
          HandoffFile(
            ordinal: 0,
            path: w.paths.stagedFile(entry.id, 0, 'epub'),
            mimeType: 'application/epub+zip',
          ),
        ],
      );
      await w.swap.inner.handOff(request);
      await w.swap.inner.handOff(request);
      expect(await w.textRows(), 1);
    });

    test('two calls at once share one ingest', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      final real = w.swap.inner;
      final hold = _Hold(real);
      w.swap.inner = hold;
      await w.enqueue(book, w.descriptor(bytes));
      await w.finishFile(bytes);
      await hold.entered.future;
      final entry = await w.entry();
      final request = HandoffRequest(
        entry: entry,
        files: [
          HandoffFile(
            ordinal: 0,
            path: w.paths.stagedFile(entry.id, 0, 'epub'),
            mimeType: 'application/epub+zip',
          ),
        ],
      );
      final a = real.handOff(request);
      final b = real.handOff(request);
      hold.gate.complete();
      await Future.wait([a, b]);
      await w.rig.settle();
      expect(w.texts.worker.prepares, 1);
      expect(await w.textRows(), 1);
      expect((await w.entry()).state, DownloadEntryState.finished);
    });

    test('cancel during hand-off answers ControlAlreadyFinished', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      final hold = _Hold(w.swap.inner);
      w.swap.inner = hold;
      await w.enqueue(book, w.descriptor(bytes));
      await w.finishFile(bytes);
      await hold.entered.future;
      expect((await w.entry()).state, DownloadEntryState.active);

      expect(
        await w.rig.manager.cancel(w.rig.idOf(textTitle)),
        isA<ControlAlreadyFinished>(),
      );
      hold.gate.complete();
      await w.rig.settle();
      expect((await w.entry()).state, DownloadEntryState.finished);
      expect(await w.texts.service.linkOf(book), isNotNull);
    });
  });

  group('quiet', () {
    test('text entries post no surface; audiobooks do', () {
      expect(DownloadKind.text.postsSurfaces, isFalse);
      expect(DownloadKind.audiobook.postsSurfaces, isTrue);
    });

    test('the entry is in the Downloads list throughout and the audiobook '
        'hand-off is never used', () async {
      final w = await TextDownloadWorld.create();
      final book = await w.book();
      final bytes = w.texts.fixture('sample-book.epub');
      await w.enqueue(book, w.descriptor(bytes));
      var listed = await w.rig.store.queue();
      expect(listed.single.kind, DownloadKind.text);
      expect(listed.single.title, textTitle);
      await w.serve(bytes);
      listed = await w.rig.store.queue();
      expect(listed.single.state, DownloadEntryState.finished);
      expect(listed.single.kind.postsSurfaces, isFalse);
      expect(w.rig.audiobooks.requests, isEmpty);
    });
  });

  group('over the fake range server', () {
    test('a wrong SHA-256 is caught by the real engine path', () async {
      final server = await FakeRangeServer.start();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final url = server.file('t.bin', {'size': 2000});
      final request = await client.getUrl(url);
      final response = await request.close();
      final bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
      expect(bytes, hasLength(2000));

      final w = await TextDownloadWorld.create();
      final book = await w.book();
      await w.enqueue(book, w.descriptor(bytes, sha: 'f' * 64));
      await w.serve(bytes);
      await w.serve(bytes);
      expect((await w.entry()).state, DownloadEntryState.needsAttention);
      expect(await w.texts.service.linkOf(book), isNull);
    });
  });
}

/// Runs [inner], then never answers: the process dies after the commit.
final class _DiesAfter implements HandoffHandler {
  _DiesAfter(this.inner, this.committed);

  final HandoffHandler inner;
  final Completer<void> committed;

  @override
  Future<void> handOff(HandoffRequest request) async {
    await inner.handOff(request);
    committed.complete();
    await Completer<void>().future;
  }
}

/// Holds the hand-off until [gate] completes.
final class _Hold implements HandoffHandler {
  _Hold(this.inner);

  final HandoffHandler inner;
  final Completer<void> entered = Completer<void>();
  final Completer<void> gate = Completer<void>();

  @override
  Future<void> handOff(HandoffRequest request) async {
    if (!entered.isCompleted) entered.complete();
    await gate.future;
    await inner.handOff(request);
  }
}
