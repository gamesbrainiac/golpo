import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:test/test.dart';

/// Counts the calls the availability check makes.
final class _CountingAccess extends FakeDocumentAccess {
  int grantCalls = 0;
  final List<int> statSizes = [];

  @override
  Future<List<DocumentGrant>> persistedGrants() {
    grantCalls++;
    return super.persistedGrants();
  }

  @override
  Future<List<DocumentStat>> stat(List<String> uris) {
    statSizes.add(uris.length);
    return super.stat(uris);
  }
}

final class _NoCopiedFiles implements FileExistenceChecker {
  const _NoCopiedFiles();

  @override
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  }) async => ExistenceReport(missing: paths.toSet(), workerName: null);
}

final class _Env {
  _Env() {
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    access = _CountingAccess();
    reader = FakeLinkedDocumentReader(access: access);
    relocator = LibraryRelocator(
      repository: repo,
      resolver: const StorageResolver(FixedStorageRoot('/unused-root')),
      fileSystem: _unusedFileSystem,
      copyEngine: _unusedEngine,
      metadataReader: _unusedReader,
      documents: access,
      linkedReader: reader,
    );
    availability = LibraryAvailability(
      repo,
      const StorageResolver(FixedStorageRoot('/unused-root')),
      scanChecker: const _NoCopiedFiles(),
      documents: access,
      statBatch: 2,
    );
  }

  late final LibraryDatabase db;
  late final DriftLibraryRepository repo;
  late final _CountingAccess access;
  late final FakeLinkedDocumentReader reader;
  late final LibraryRelocator relocator;
  late final LibraryAvailability availability;

  static final ImportFileSystem _unusedFileSystem = _Unused();
  static const CopyEngine _unusedEngine = _UnusedEngine();
  static final MetadataReader _unusedReader = _Unused();

  /// A linked book of parts at the document URIs [uris] (each its own
  /// grant), named like the last URI segment.
  Future<LibraryBook> book(
    String title,
    List<String> uris, {
    String? grant,
    int size = 1000,
    int durationMs = 60000,
  }) {
    for (final uri in uris) {
      final name = uri.split('/').last;
      access.addDocument(
        uri,
        displayName: name,
        sizeBytes: size,
        parentTree: grant,
        relativePath: name,
      );
      if (grant == null) access.seedGrant(uri);
    }
    return repo.createBook(
      NewBook(
        title: title,
        files: [
          for (final uri in uris)
            NewBookFile(
              relativePath: uri.split('/').last,
              sizeBytes: size,
              durationMs: durationMs,
              link: LinkedLocation(
                documentUri: uri,
                grantUri: grant ?? uri,
                displayName: uri.split('/').last,
                modifiedAt: DateTime.utc(2026),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> close() => db.close();
}

final class _Unused implements ImportFileSystem, MetadataReader {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('not used by a linked relocate');
}

final class _UnusedEngine implements CopyEngine {
  const _UnusedEngine();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('a linked relocate never copies');
}

void main() {
  late _Env env;

  setUp(() => env = _Env());
  tearDown(() => env.close());

  group('availability of linked parts', () {
    test('a gone document and removed access are told apart', () async {
      final gone = await env.book('gone', ['content://d/gone.m4b']);
      final revoked = await env.book('revoked', ['content://d/revoked.m4b']);
      final fine = await env.book('fine', ['content://d/fine.m4b']);
      env.access
        ..removeDocument('content://d/gone.m4b')
        ..revoke('content://d/revoked.m4b');

      expect(await env.availability.scanAll(), ScanOutcome.completed);

      final a = env.availability;
      expect(a.availabilityOf(gone.id)!.status, AvailabilityStatus.missing);
      expect(a.availabilityOf(gone.id)!.accessRemoved, isFalse);
      expect(a.availabilityOf(revoked.id)!.status, AvailabilityStatus.missing);
      expect(a.availabilityOf(revoked.id)!.accessRemoved, isTrue);
      expect(a.availabilityOf(fine.id)!.isAvailable, isTrue);
    });

    test('a file that is only in iCloud is told apart from a gone one, and '
        'nothing is opened to find out', () async {
      final cloud = await env.book('cloud', ['content://d/c.m4b']);
      final mixed = await env.book('mixed', ['content://d/1', 'content://d/2']);
      env.access
        ..addDocument(
          'content://d/c.m4b',
          displayName: 'c.m4b',
          downloaded: false,
        )
        ..addDocument('content://d/1', displayName: '1', downloaded: false)
        ..removeDocument('content://d/2');
      await env.availability.scanAll();

      final state = env.availability.availabilityOf(cloud.id)!;
      expect(state.status, AvailabilityStatus.missing);
      expect(state.needsDownload, isTrue);
      expect(state.accessRemoved, isFalse);
      final both = env.availability.availabilityOf(mixed.id)!;
      expect(both.missingFileIndexes, [0, 1]);
      expect(both.notDownloadedFileIndexes, [0]);
      expect(both.needsDownload, isFalse, reason: 'one is really gone');
      expect(env.access.openHandles, isEmpty);

      env.access.addDocument('content://d/c.m4b', displayName: 'c.m4b');
      final later = (await env.availability.checkBook(cloud.id))!;
      expect(later.isAvailable, isTrue, reason: 'downloaded in Files');
      expect(later.needsDownload, isFalse);
    });

    test('opening a book that is only in iCloud says so', () async {
      final cloud = await env.book('cloud', ['content://d/c.m4b']);
      final mixed = await env.book('mixed', ['content://d/1', 'content://d/2']);
      env.access
        ..addDocument(
          'content://d/c.m4b',
          displayName: 'c.m4b',
          downloaded: false,
        )
        ..addDocument('content://d/1', displayName: '1', downloaded: false)
        ..removeDocument('content://d/2');
      final source = LibraryBookSource(
        env.repo,
        const StorageResolver(FixedStorageRoot('/unused-root')),
        documents: env.access,
      );
      Matcher missing({required bool notDownloaded}) => throwsA(
        isA<BookSourceException>()
            .having((e) => e.failure, 'failure', BookSourceFailure.missingFiles)
            .having((e) => e.notDownloaded, 'notDownloaded', notDownloaded),
      );
      await expectLater(source.open(cloud.id), missing(notDownloaded: true));
      await expectLater(source.open(mixed.id), missing(notDownloaded: false));
    });

    test(
      'a linked file is named by its display name, not its address',
      () async {
        const uri = 'bookmark:0f8fad5b-d9cb-469f-a165-70867728950e';
        env.access
          ..addDocument(uri, displayName: 'Dune.m4b', sizeBytes: 5)
          ..seedGrant(uri);
        final book = await env.repo.createBook(
          NewBook(
            title: 'Dune',
            files: [
              NewBookFile(
                relativePath: 'Dune.m4b',
                durationMs: 60000,
                link: LinkedLocation(
                  documentUri: uri,
                  grantUri: uri,
                  displayName: 'Dune.m4b',
                  modifiedAt: DateTime.utc(2026),
                ),
              ),
            ],
          ),
        );
        final playable = await LibraryBookSource(
          env.repo,
          const StorageResolver(FixedStorageRoot('/unused-root')),
          documents: env.access,
        ).open(book.id);
        expect(playable.files.single.location, uri);
        expect(playable.files.single.displayName, 'Dune.m4b');
      },
    );

    test('one grants call per scan, then stat in batches', () async {
      for (var i = 0; i < 5; i++) {
        await env.book('b$i', ['content://d/f$i.mp3']);
      }
      await env.availability.scanAll();
      expect(env.access.grantCalls, 1);
      expect(env.access.statSizes, [2, 2, 1]);
    });

    test('a failing platform call flags nothing', () async {
      final book = await env.book('b', ['content://d/f.mp3']);
      final broken = LibraryAvailability(
        env.repo,
        const StorageResolver(FixedStorageRoot('/unused-root')),
        scanChecker: const _NoCopiedFiles(),
        documents: _Throwing(),
      );
      await broken.scanAll();
      expect(broken.availabilityOf(book.id)!.isAvailable, isTrue);
    });
  });

  group('relocateLinked', () {
    test('a book that is only in iCloud can be linked to a downloaded copy, '
        'but not to another file that is only there', () async {
      final book = await env.book('b', ['content://d/f.m4b']);
      env.access
        ..addDocument(
          'content://d/f.m4b',
          displayName: 'f.m4b',
          downloaded: false,
        )
        ..addDocument(
          'content://e/f.m4b',
          displayName: 'f.m4b',
          sizeBytes: 1000,
          downloaded: false,
        )
        ..seedGrant('content://e/f.m4b');
      Future<RelocateOutcome> pick() async =>
          (await env.relocator.relocateLinked(
            bookId: book.id,
            documentUris: ['content://e/f.m4b'],
          )).items.single.outcome;
      expect(
        await pick(),
        isA<RelocateRejected>().having(
          (r) => r.reason,
          'reason',
          RejectionReason.notDownloaded,
        ),
      );
      env.access.addDocument(
        'content://e/f.m4b',
        displayName: 'f.m4b',
        sizeBytes: 1000,
      );
      expect(await pick(), isA<RelocatedPart>());
    });

    test('links the picked document, releases the old grant, keeps '
        'progress', () async {
      final book = await env.book('Dune', ['content://old/dune.m4b']);
      env.access.removeDocument('content://old/dune.m4b');
      env.access.addDocument(
        'content://new/dune.m4b',
        displayName: 'dune.m4b',
        sizeBytes: 1000,
      );
      env.access.seedGrant('content://new/dune.m4b');

      final report = await env.relocator.relocateLinked(
        bookId: book.id,
        documentUris: ['content://new/dune.m4b'],
      );

      expect(report.relocatedCount, 1);
      final after = (await env.repo.getBook(book.id))!;
      expect(after.files.single.link!.documentUri, 'content://new/dune.m4b');
      expect(after.files.single.link!.grantUri, 'content://new/dune.m4b');
      expect(after.files.single.durationMs, 60000);
      final grants = {
        for (final g in await env.access.persistedGrants()) g.uri,
      };
      expect(grants, {'content://new/dune.m4b'});
      expect(await env.repo.referencedGrantUris(), {'content://new/dune.m4b'});
      expect(await env.repo.pendingGrantReleases(), isEmpty);
    });

    test('a different name or size waits for the user', () async {
      final book = await env.book('Dune', ['content://old/dune.m4b']);
      env.access.removeDocument('content://old/dune.m4b');
      env.access.addDocument(
        'content://new/other.m4b',
        displayName: 'other.m4b',
        sizeBytes: 999,
      );
      env.access.seedGrant('content://new/other.m4b');
      env.reader.metadata['content://new/other.m4b'] = AudioMetadata(
        format: AudioFormat.m4b,
        duration: const Duration(minutes: 5),
      );

      final first = await env.relocator.relocateLinked(
        bookId: book.id,
        documentUris: ['content://new/other.m4b'],
      );
      expect(first.needingConfirmation, hasLength(1));
      expect(env.access.openHandles, isEmpty);
      expect(
        (await env.repo.getBook(book.id))!.files.single.link!.documentUri,
        'content://old/dune.m4b',
      );

      final second = await env.relocator.relocateLinked(
        bookId: book.id,
        documentUris: ['content://new/other.m4b'],
        confirmed: {'content://new/other.m4b'},
      );
      expect(second.relocatedCount, 1);
    });

    test('a close duration matches a different name', () async {
      final book = await env.book('Dune', ['content://old/dune.m4b']);
      env.access.removeDocument('content://old/dune.m4b');
      env.access.addDocument(
        'content://new/renamed.m4b',
        displayName: 'renamed.m4b',
        sizeBytes: 1000,
      );
      env.access.seedGrant('content://new/renamed.m4b');
      env.reader.metadata['content://new/renamed.m4b'] = AudioMetadata(
        format: AudioFormat.m4b,
        duration: const Duration(seconds: 61),
      );
      final report = await env.relocator.relocateLinked(
        bookId: book.id,
        documentUris: ['content://new/renamed.m4b'],
      );
      expect(report.relocatedCount, 1);
    });

    test('a re-picked folder matches parts by display path and keeps a '
        'grant that other parts use', () async {
      final book = await env.repo.createBook(
        NewBook(
          title: 'Epic',
          files: [
            for (final n in ['01', '02'])
              NewBookFile(
                relativePath: 'Disc 1/$n.mp3',
                sizeBytes: 1000,
                durationMs: 60000,
                link: LinkedLocation(
                  documentUri: 'content://tree-old/$n',
                  grantUri: 'content://tree-old',
                  displayName: '$n.mp3',
                  modifiedAt: DateTime.utc(2026),
                ),
              ),
          ],
        ),
      );
      env.access
        ..addTree('content://tree-old')
        ..seedGrant('content://tree-old')
        ..addTree('content://tree-new')
        ..addDocument(
          'content://tree-new/a',
          displayName: '01.mp3',
          sizeBytes: 1000,
          parentTree: 'content://tree-new',
          relativePath: 'Disc 1/01.mp3',
        )
        ..addDocument(
          'content://tree-new/b',
          displayName: '02.mp3',
          sizeBytes: 1000,
          parentTree: 'content://tree-new',
          relativePath: 'Disc 1/02.mp3',
        )
        ..seedGrant('content://tree-new');

      final report = await env.relocator.relocateLinked(
        bookId: book.id,
        treeUri: 'content://tree-new',
      );

      expect(report.relocatedCount, 2);
      final files = (await env.repo.getBook(book.id))!.files;
      expect(files.map((f) => f.link!.documentUri), [
        'content://tree-new/a',
        'content://tree-new/b',
      ]);
      expect(files.map((f) => f.link!.grantUri).toSet(), {
        'content://tree-new',
      });
      expect(await env.repo.referencedGrantUris(), {'content://tree-new'});
      expect((await env.access.persistedGrants()).map((g) => g.uri), [
        'content://tree-new',
      ]);
    });

    test('the grant of a part that stays missing is kept', () async {
      final book = await env.book('Two', [
        'content://old/a.mp3',
        'content://old/b.mp3',
      ]);
      env.access
        ..removeDocument('content://old/a.mp3')
        ..removeDocument('content://old/b.mp3')
        ..addDocument(
          'content://new/a.mp3',
          displayName: 'a.mp3',
          sizeBytes: 1000,
        )
        ..seedGrant('content://new/a.mp3');
      final report = await env.relocator.relocateLinked(
        bookId: book.id,
        documentUris: ['content://new/a.mp3'],
      );
      expect(report.relocatedCount, 1);
      expect(await env.repo.referencedGrantUris(), {
        'content://new/a.mp3',
        'content://old/b.mp3',
      });
      expect(
        (await env.access.persistedGrants()).map((g) => g.uri),
        contains('content://old/b.mp3'),
      );
    });
  });
}

final class _Throwing extends FakeDocumentAccess {
  @override
  Future<List<DocumentGrant>> persistedGrants() =>
      throw const DocumentException(DocumentErrorKind.other, 'boom');
}
