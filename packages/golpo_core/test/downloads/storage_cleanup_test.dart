@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/import_test_file_systems.dart';
import '../support/linking_file_system.dart';

void main() {
  group('storage checks', () {
    late DownloadManagerRig rig;

    DownloadDescriptor files(String slug, List<int> sizes) =>
        DownloadManagerRig.descriptor(slug: slug, sizes: sizes);

    tearDown(() => rig.close());

    test('the start check needs the remaining bytes plus 10 percent', () async {
      expect(DownloadLimits.storageMarginPercent, 10);
      expect(StoragePolicy.requiredFor(2000000000), 2200000000);
      rig = DownloadManagerRig(freeBytes: 1000000000);
      await rig.enqueue('Big', descriptor: files('big', [2000000000]));
      expect(rig.engine.started, isEmpty);
      final entry = await rig.entryOf('Big');
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, 'low-storage');
      final shortfall = await rig.manager.storageShortfall(entry.id);
      expect(shortfall!.message, 'Needs 2.2 GB, 1 GB free');
      expect(StorageShortfall.action, 'Manage storage');
    });

    test('exactly enough free space starts the entry', () async {
      rig = DownloadManagerRig(freeBytes: 1100);
      await rig.enqueue('Fits', descriptor: files('fits', [1000]));
      expect(rig.transferringTitles, ['Fits']);
    });

    test('a failing re-check before a further file waits and keeps '
        'finished files; freed space continues with that file', () async {
      rig = DownloadManagerRig(freeBytes: 5000);
      await rig.enqueue('Two', descriptor: files('two', [1000, 1000]));
      rig.freeSpace!.free = 500;
      await rig.completeFile('Two', 0);
      final entry = await rig.entryOf('Two');
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, 'low-storage');
      final stored = await rig.store.files(entry.id);
      expect(stored[0].state, DownloadFileState.complete);
      expect(stored[1].state, DownloadFileState.pending);
      expect(rig.engine.started, hasLength(1));
      rig.freeSpace!.free = 5000;
      await rig.settle();
      expect(rig.transferringTitles, ['Two']);
      expect(rig.engine.started.last.ordinal, 1);
    });

    test('a full disk pauses into low-storage, keeps the partial data, is '
        'not an attempt and resumes when more space is free', () async {
      rig = DownloadManagerRig(freeBytes: 5000);
      await rig.enqueue('Disk', descriptor: files('disk', [1000]));
      rig.engine.progress(rig.transferOf('Disk', 0), 400);
      await rig.settle();
      rig.engine.fail(
        rig.transferOf('Disk', 0),
        TransferFailureKind.storageFull,
      );
      await rig.settle();
      final entry = await rig.entryOf('Disk');
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, 'low-storage');
      final file = (await rig.store.files(entry.id)).single;
      expect(file.state, DownloadFileState.pending);
      expect(file.attempts, 0);
      expect(rig.engine.cancelled, isEmpty);
      // Not restarted by itself, even though the probe still reports 5000.
      expect(rig.engine.started, hasLength(1));
      rig.freeSpace!.free = 5000; // a change event with nothing more free
      await rig.settle();
      expect(rig.engine.started, hasLength(1));
      rig.freeSpace!.free = 9000;
      await rig.settle();
      expect(rig.engine.started, hasLength(2));
      expect(rig.engine.started.last.offset, 400);
      expect(rig.engine.running, {rig.transferOf('Disk', 0)});
    });

    test('other active entries that cannot fit wait too', () async {
      rig = DownloadManagerRig(freeBytes: 5000);
      await rig.enqueue('A', descriptor: files('a', [1000]));
      await rig.enqueue('B', descriptor: files('b', [1000]));
      rig.freeSpace!.free = 1000;
      rig.engine.fail(rig.transferOf('A', 0), TransferFailureKind.storageFull);
      await rig.settle();
      expect(await rig.titlesIn(DownloadEntryState.waiting), ['A', 'B']);
      expect(rig.engine.paused, contains(rig.transferOf('B', 0)));
      expect(await rig.titlesIn(DownloadEntryState.needsAttention), isEmpty);
    });

    test('without a probe a full disk needs attention as before', () async {
      rig = DownloadManagerRig();
      await rig.enqueue('NoProbe', descriptor: files('np', [1000]));
      rig.engine.fail(
        rig.transferOf('NoProbe', 0),
        TransferFailureKind.storageFull,
      );
      await rig.settle();
      expect((await rig.entryOf('NoProbe')).stateReason, 'storage-full');
    });
  });

  group('partial data cleanup', () {
    late MemoryImportFileSystem memory;
    late LinkingFileSystem fs;
    late DownloadManagerRig rig;
    late FakeDownloadKeyVault vault;

    setUp(() {
      memory = MemoryImportFileSystem()
        ..addFile('/library/books/book.m4b', [1, 2, 3])
        ..addFile('/library/covers/c.jpg', [4]);
      fs = LinkingFileSystem(memory);
      vault = FakeDownloadKeyVault();
      rig = DownloadManagerRig(fileSystem: fs, keyVault: vault);
    });

    tearDown(() => rig.close());

    List<String> library() => memory.filesUnder('/library');

    void expectLibraryIntact() {
      expect(library(), ['/library/books/book.m4b', '/library/covers/c.jpg']);
      expect(
        fs.deleted.where((p) => fs.realPath(p).startsWith('/library')),
        isEmpty,
      );
    }

    Future<String> halfFinished() async {
      await rig.enqueue(
        'Half',
        descriptor: DownloadManagerRig.descriptor(
          slug: 'half',
          files: 2,
          encrypted: true,
        ),
      );
      final id = rig.idOf('Half');
      vault.put(
        id,
        0,
        FileKeyMaterial(
          scheme: ContentKeyScheme.aes256Ctr,
          key: List.filled(32, 7),
          iv: List.filled(16, 1),
        ),
      );
      memory
        ..addFile('/downloads/$id/0.part', [1])
        ..addFile('/downloads/$id/staged/0', [1])
        ..addFile('/downloads/$id/1.part', [1])
        ..addFile('/downloads/$id/1.decrypting.tmp', [1])
        ..addFile('/downloads/$id/staged/1.decrypting', [1]);
      return id;
    }

    test('cancel removes part, staged and temp files and the folder; '
        'the library is untouched', () async {
      final id = await halfFinished();
      expect(await rig.manager.cancel(id), isA<ControlDone>());
      expect(memory.filesUnder('/downloads'), isEmpty);
      expect(memory.directoriesUnder('/downloads'), isEmpty);
      expect(vault.holdsKeysOf(id), isFalse);
      expectLibraryIntact();
    });

    test('the sweep removes what no entry refers to and keeps what one '
        'does', () async {
      final id = await halfFinished();
      await rig.manager.pause(id);
      memory
        ..addFile('/downloads/gone-entry/0.part', [1])
        ..addFile('/downloads/gone-entry/staged/0', [1])
        ..addFile('/downloads/7.part', [1])
        ..addFile('/downloads/id-99.part', [1])
        ..addFile('/downloads/notes.txt', [1])
        ..addFile('/downloads/$id/9.part', [1]);
      final report = await rig.manager.sweepOrphans();
      expect(report.failed, isEmpty);
      expect(memory.filesUnder('/downloads'), [
        '/downloads/$id/0.part',
        '/downloads/$id/1.part',
        '/downloads/$id/staged/0',
        '/downloads/notes.txt',
      ]);
      expectLibraryIntact();
    });

    test('the sweep leaves an active entry alone', () async {
      await rig.enqueue('Live');
      final id = rig.idOf('Live');
      memory.addFile('/downloads/$id/0.part.tmp', [1]);
      await rig.manager.sweepOrphans();
      expect(memory.lengthOf('/downloads/$id/0.part.tmp'), 1);
    });

    test(
      'a failed removal is tolerated and retried at the next sweep',
      () async {
        final id = await halfFinished();
        expect(await rig.manager.cancel(id), isA<ControlDone>());
        memory.addFile('/downloads/$id/0.part', [1]);
        fs.failing.add('/downloads/$id');
        final first = await rig.manager.sweepOrphans();
        expect(first.failed, ['/downloads/$id']);
        expect(memory.lengthOf('/downloads/$id/0.part'), 1);
        fs.failing.clear();
        final second = await rig.manager.sweepOrphans();
        expect(second.removed, ['/downloads/$id']);
        expect(memory.filesUnder('/downloads'), isEmpty);
      },
    );

    test(
      'a cancel whose folder cannot be deleted still removes the entry',
      () async {
        final id = await halfFinished();
        fs.failing.add('/downloads/$id');
        expect(await rig.manager.cancel(id), isA<ControlDone>());
        expect(await rig.store.find(id), isNull);
        expect(memory.lengthOf('/downloads/$id/0.part'), 1);
        fs.failing.clear();
        await rig.manager.sweepOrphans();
        expect(memory.filesUnder('/downloads'), isEmpty);
      },
    );

    group('path guard', () {
      test('deletes outside the downloads root are refused', () async {
        final cleanup = rig.cleanup!;
        for (final path in [
          '/library/books',
          '/library/books/book.m4b',
          '/downloads/../library/books',
          '/downloads/x/../../library/books',
          '/downloads/./../library',
          '/downloads',
          '/downloads/',
          '/downloadsX/a',
          'library/books',
        ]) {
          await expectLater(
            cleanup.deleteDirectory(path),
            throwsA(isA<ArgumentError>()),
            reason: path,
          );
          await expectLater(
            cleanup.deleteFile(path),
            throwsA(isA<ArgumentError>()),
            reason: path,
          );
        }
        expectLibraryIntact();
      });

      test('corrupted rows with paths as ids never delete anything', () async {
        for (final bad in ['/library/books', '../library', 'a/../../library']) {
          await rig.store.enqueue(
            id: bad,
            kind: DownloadKind.audiobook,
            bookId: 'b-$bad',
            pluginId: rigPluginId,
            itemId: bad,
            title: bad,
            files: const [
              NewDownloadFile(sizeBytes: 1, mimeType: 'audio/mpeg'),
            ],
          );
          await rig.manager.cancel(bad);
        }
        await rig.manager.sweepOrphans();
        expectLibraryIntact();
      });

      test('a symbolic link is never followed or deleted through', () async {
        await rig.enqueue('Linked');
        final id = rig.idOf('Linked');
        await rig.manager.pause(id);
        fs.links['/downloads/evil'] = '/library/books';
        fs.links['/downloads/$id'] = '/library/books';
        fs.links['/downloads/9.part'] = '/library/covers/c.jpg';
        await rig.manager.sweepOrphans();
        expectLibraryIntact();
        await rig.manager.cancel(id);
        expectLibraryIntact();
        expect(fs.links.containsKey('/downloads/$id'), isTrue);
      });

      test('a link inside an entry folder is not followed', () async {
        final id = await halfFinished();
        await rig.manager.pause(id);
        fs.links['/downloads/$id/0.tmp'] = '/library/books';
        fs.links['/downloads/$id/staged'] = '/library/books';
        await rig.manager.sweepOrphans();
        expectLibraryIntact();
        await rig.manager.cancel(id);
        expectLibraryIntact();
      });
    });
  });
}
