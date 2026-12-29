// Reading narrator, series and ISBN once for the books that were already in
// the library (complete-book-details task 2.3).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:test/test.dart';

import '../support/book_metadata_support.dart';

AudioMetadata _tags({
  String? narrator = 'Ann Reader',
  String? series = 'Saga',
  String? number = '2',
  String? isbn = '978-0-306-40615-7',
  String? author,
}) => AudioMetadata(
  format: AudioFormat.m4b,
  duration: const Duration(minutes: 5),
  narrator: narrator,
  series: series,
  seriesNumber: number,
  isbn: isbn,
  author: author,
);

/// Answers from a table the test can still change, and records the reads.
final class _TableReader implements MetadataReader {
  final Map<String, Object> table = {};
  final List<String> requestedPaths = [];

  @override
  Future<AudioMetadata> read(String location, {AudioFormat? format}) async {
    requestedPaths.add(location);
    final result = table[location];
    if (result is AudioMetadata) return result;
    if (result is MetadataReadException) throw result;
    throw const MetadataReadException(
      MetadataReadErrorKind.fileNotFound,
      'no file',
    );
  }
}

/// Counts how many reads of [inner] run at once.
final class _CountingReader implements MetadataReader {
  _CountingReader(this.inner);

  final _TableReader inner;
  int running = 0;
  int mostAtOnce = 0;

  @override
  Future<AudioMetadata> read(String location, {AudioFormat? format}) async {
    running++;
    mostAtOnce = max(mostAtOnce, running);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return await inner.read(location, format: format);
    } finally {
      running--;
    }
  }
}

void main() {
  late Directory tmp;
  late String root;
  late LibraryDatabase db;
  late DriftLibraryRepository repo;
  late DriftSettingsStore settings;
  late StorageResolver resolver;
  late _TableReader reader;
  Map<String, Object> table() => reader.table;
  late FakeDocumentAccess access;
  late FakeLinkedDocumentReader linked;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('golpo_backfill_');
    root = '${tmp.resolveSymbolicLinksSync()}/root';
    Directory(root).createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    repo = DriftLibraryRepository(db);
    settings = DriftSettingsStore(db);
    resolver = StorageResolver(FixedStorageRoot(root));
    reader = _TableReader();
    access = FakeDocumentAccess();
    linked = FakeLinkedDocumentReader(access: access);
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  FileDetailsBackfill backfill({
    MetadataReader? using,
    Future<void> Function()? untilFree,
    int batchSize = 3,
  }) => FileDetailsBackfill(
    repository: repo,
    resolver: resolver,
    settings: settings,
    reader: using ?? reader,
    documents: access,
    linkedReader: linked,
    untilFree: untilFree,
    batchSize: batchSize,
    pause: Duration.zero,
  );

  String pathOf(String id, [String name = 'a.m4b']) => '$root/Books/$id/$name';

  Future<String> copied(
    String id, {
    Object? tags,
    String name = 'a.m4b',
  }) async {
    await repo.createBook(
      NewBook(
        id: id,
        title: id,
        files: [NewBookFile(relativePath: name, durationMs: 1000)],
      ),
    );
    if (tags != null) table()[pathOf(id, name)] = tags;
    return id;
  }

  Future<String> linkedBook(
    String id, {
    AudioMetadata? tags,
    bool downloaded = true,
    bool granted = true,
  }) async {
    final uri = 'content://docs/$id';
    access.addDocument(
      uri,
      displayName: '$id.m4b',
      sizeBytes: 10,
      downloaded: downloaded,
    );
    if (granted) access.seedGrant(uri);
    if (tags != null) linked.metadata[uri] = tags;
    await repo.createBook(
      NewBook(
        id: id,
        title: id,
        files: [
          NewBookFile(
            relativePath: '$id.m4b',
            durationMs: 1000,
            link: LinkedLocation(
              documentUri: uri,
              grantUri: uri,
              displayName: '$id.m4b',
              modifiedAt: DateTime.utc(2026),
            ),
          ),
        ],
      ),
    );
    return id;
  }

  Future<Map<String, String>> detailsOf(String id) async =>
      describeMetadata(await repo.getMetadata(id));

  Future<bool> isDone(String id) async =>
      await settings.getBool(FileDetailsBackfill.doneKey(id)) ?? false;

  test('a book gets its narrator, series and ISBN from the file, once', () async {
    await copied('one', tags: _tags());
    final first = await backfill().run();
    expect(first.read, 1);
    expect(await detailsOf('one'), {
      'narrators': '[Ann Reader] @ file',
      'series': 'BookSeries(Saga, 2) @ file',
      'isbn': '9780306406157 @ file',
    });
    expect(await isDone('one'), isTrue);
    expect(reader.requestedPaths, hasLength(1));

    // After a restart (a new object on the same database) it is not read again.
    final second = await backfill().run();
    expect(second.alreadyDone, 1);
    expect(second.read, 0);
    expect(reader.requestedPaths, hasLength(1));
  });

  test('the file replaces a plugin value and never the user\'s', () async {
    await copied('mixed', tags: _tags(author: 'Writer'));
    await repo.fillMissingDetails(
      'mixed',
      details: const BookDetailValues(
        narrators: ['Plugin Voice'],
        series: BookSeries('Other', '9'),
      ),
      source: const DetailSource.plugin('org.example.meta'),
    );
    await repo.updateBookDetails(
      'mixed',
      isbn: const FieldChange('9780306406157'),
      series: const FieldChange(null),
    );
    await backfill().run();
    expect(await detailsOf('mixed'), {
      'author': 'Writer @ file',
      'narrators': '[Ann Reader] @ file',
      'series': 'cleared @ user',
      'isbn': '9780306406157 @ user',
    });
  });

  test(
    'a book whose file is missing is skipped and read when it is back',
    () async {
      await copied('gone');
      final first = await backfill().run();
      expect(first.skipped, 1);
      expect(await isDone('gone'), isFalse);
      expect(await detailsOf('gone'), isEmpty);

      table()[pathOf('gone')] = _tags();
      final second = await backfill().run();
      expect(second.read, 1);
      expect(await isDone('gone'), isTrue);
      expect((await detailsOf('gone')).keys, contains('narrators'));
    },
  );

  test('an unreadable file is skipped without an error', () async {
    await copied(
      'bad',
      tags: const MetadataReadException(
        MetadataReadErrorKind.corruptFile,
        'not audio',
      ),
    );
    final result = await backfill().run();
    expect(result.skipped, 1);
    expect(await isDone('bad'), isFalse);
  });

  test('a book with no details in its tags is done too', () async {
    await copied(
      'plain',
      tags: _tags(narrator: null, series: null, number: null, isbn: null),
    );
    await backfill().run();
    expect(await detailsOf('plain'), isEmpty);
    expect(await isDone('plain'), isTrue);
  });

  test('parts that disagree give no narrator', () async {
    await repo.createBook(
      const NewBook(
        id: 'parts',
        title: 'parts',
        files: [
          NewBookFile(relativePath: 'a.mp3', durationMs: 1),
          NewBookFile(relativePath: 'b.mp3', durationMs: 1),
        ],
      ),
    );
    table()[pathOf('parts', 'a.mp3')] = _tags(narrator: 'Ann', isbn: null);
    table()[pathOf('parts', 'b.mp3')] = _tags(narrator: 'Bo', isbn: null);
    await backfill().run();
    expect((await detailsOf('parts')).keys, ['series']);
  });

  group('a book that is still being added', () {
    test('is left alone while its marker is there', () async {
      await copied('fresh', tags: _tags());
      File(pathOf('fresh', ImportLayout.inProgressMarker))
          .createSync(recursive: true);
      final result = await backfill().run();
      expect(result.skipped, 1);
      expect(reader.requestedPaths, isEmpty);
      expect(await isDone('fresh'), isFalse);

      File(pathOf('fresh', ImportLayout.inProgressMarker)).deleteSync();
      expect((await backfill().run()).read, 1);
    });

    test('no batch starts while an import is running', () async {
      await copied('queued', tags: _tags());
      final free = Completer<void>();
      final run = backfill(untilFree: () => free.future).run();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(reader.requestedPaths, isEmpty);
      free.complete();
      expect((await run).read, 1);
    });

    test('a stop ends the wait', () async {
      await copied('queued', tags: _tags());
      final token = ImportCancelToken();
      final run = backfill(untilFree: () => Completer<void>().future)
          .run(cancelToken: token);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      token.cancel();
      final result = await run;
      expect(result.cancelled, isTrue);
      expect(reader.requestedPaths, isEmpty);
    });
  });

  test('a few books are read at a time', () async {
    for (var i = 0; i < 8; i++) {
      await copied('b$i', tags: _tags());
    }
    final counting = _CountingReader(reader);
    final result = await backfill(using: counting, batchSize: 3).run();
    expect(result.read, 8);
    expect(counting.mostAtOnce, 3);
  });

  group('linked files', () {
    test('are read through the document, which is closed again', () async {
      await linkedBook('doc', tags: _tags());
      final result = await backfill().run();
      expect(result.read, 1);
      expect(linked.metadataReads, ['content://docs/doc']);
      expect(access.openHandles, isEmpty);
      expect((await detailsOf('doc'))['narrators'], '[Ann Reader] @ file');
    });

    test(
      'with a revoked grant are skipped, then read when it is back',
      () async {
        await linkedBook('lost', tags: _tags(), granted: false);
        expect((await backfill().run()).skipped, 1);
        expect(await isDone('lost'), isFalse);
        access.seedGrant('content://docs/lost');
        expect((await backfill().run()).read, 1);
      },
    );

    test(
      'still only in the cloud are skipped, then read once downloaded',
      () async {
        await linkedBook('cloud', tags: _tags(), downloaded: false);
        expect((await backfill().run()).skipped, 1);
        expect(linked.metadataReads, isEmpty);
        access.addDocument(
          'content://docs/cloud',
          displayName: 'cloud.m4b',
          sizeBytes: 10,
        );
        access.seedGrant('content://docs/cloud');
        expect((await backfill().run()).read, 1);
      },
    );

    test('without document access are skipped', () async {
      await linkedBook('nolink', tags: _tags());
      final result = await FileDetailsBackfill(
        repository: repo,
        resolver: resolver,
        settings: settings,
        reader: reader,
        pause: Duration.zero,
      ).run();
      expect(result.skipped, 1);
    });
  });
}
