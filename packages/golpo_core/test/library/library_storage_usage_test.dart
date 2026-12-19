import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('formatBookSize', () {
    test('uses B, KB, MB and GB with up to two decimals', () {
      expect(formatBookSize(0), '0 B');
      expect(formatBookSize(1023), '1023 B');
      expect(formatBookSize(1536), '1.5 KB');
      expect(formatBookSize(52428800), '50 MB');
      expect(formatBookSize(2 * 1073741824 + 10 * 1048576), '2.01 GB');
      expect(formatBookSize(1073741824), '1 GB');
      expect(formatBookSize(-5), '0 B');
    });
  });

  group('LibraryStorageUsage with fixture files', () {
    late Directory root;
    late LibraryDatabase db;
    late DriftLibraryRepository repo;
    late LibraryStorageUsage usage;

    setUp(() {
      root = Directory.systemTemp.createTempSync('golpo_storage_');
      Directory('${root.path}/Covers').createSync();
      db = LibraryDatabase(NativeDatabase.memory());
      repo = DriftLibraryRepository(db);
      usage = LibraryStorageUsage(
        database: db,
        fileSystem: const IoImportFileSystem(),
        resolver: StorageResolver(FixedStorageRoot(root.path)),
      );
    });
    tearDown(() async {
      await db.close();
      root.deleteSync(recursive: true);
    });

    LinkedLocation link(String name) => LinkedLocation(
      documentUri: 'content://doc/$name',
      grantUri: 'content://doc/$name',
      displayName: name,
      modifiedAt: DateTime.utc(2026),
    );

    Future<LibraryBook> copied(
      String title,
      List<int> sizes, {
      int? coverBytes,
    }) async {
      final id = 'id-$title';
      String? cover;
      if (coverBytes != null) {
        cover = 'Covers/$id.jpg';
        File('${root.path}/$cover')
            .writeAsBytesSync(List.filled(coverBytes, 1));
      }
      return repo.createBook(
        NewBook(
          id: id,
          title: title,
          coverPath: cover,
          files: [
            for (var i = 0; i < sizes.length; i++)
              NewBookFile(relativePath: 'p$i.mp3', sizeBytes: sizes[i]),
          ],
        ),
      );
    }

    test('a book is its copied audio plus its cover', () async {
      final b = await copied('Dune', [30, 20], coverBytes: 7);
      final u = (await usage.bookUsage(b.id))!;
      expect(u.ownedBytes, 57);
      expect(u.isLinked, isFalse);
      expect(u.shownBytes, 57);
    });

    test('unknown id and folders have no usage', () async {
      final f = await repo.createFolder(title: 'F');
      expect(await usage.bookUsage('nope'), isNull);
      expect(await usage.bookUsage(f.id), isNull);
    });

    test('a missing cover counts as zero', () async {
      final b = await repo.createBook(
        const NewBook(
          id: 'x',
          title: 'X',
          coverPath: 'Covers/x.jpg',
          files: [NewBookFile(relativePath: 'a.mp3', sizeBytes: 5)],
        ),
      );
      expect((await usage.bookUsage(b.id))!.ownedBytes, 5);
    });

    test('a book without parts is zero bytes', () async {
      final b = await repo.createBook(const NewBook(title: 'Empty'));
      expect((await usage.bookUsage(b.id))!.ownedBytes, 0);
    });

    test('linked books are apart and not in the space Golpo uses', () async {
      await copied('Dune', [50]);
      await repo.createBook(
        NewBook(
          id: 'emma',
          title: 'Emma',
          files: [
            NewBookFile(
              relativePath: 'emma.mp3',
              sizeBytes: 100,
              link: link('emma.mp3'),
            ),
          ],
        ),
      );
      final s = await usage.summary();
      expect(s.golpoBytes, 50);
      expect(s.linkedBytes, 100);
      expect(s.copiedBookCount, 1);
      expect(s.linkedBookCount, 1);
      expect([for (final b in await usage.listBooks()) b.title], ['Dune']);
      final linked = await usage.listBooks(linked: true);
      expect([for (final b in linked) b.title], ['Emma']);
      expect(linked.single.shownBytes, 100);
    });

    test('a linked book keeps its own cover in Golpo space', () async {
      File('${root.path}/Covers/l.jpg').writeAsBytesSync([1, 2, 3]);
      await repo.createBook(
        NewBook(
          id: 'l',
          title: 'L',
          coverPath: 'Covers/l.jpg',
          files: [
            NewBookFile(relativePath: 'l.mp3', sizeBytes: 9, link: link('l')),
          ],
        ),
      );
      final s = await usage.summary();
      expect(s.golpoBytes, 3);
      expect(s.linkedBytes, 9);
    });

    test('lists largest first with stable paging', () async {
      await copied('b', [10]);
      await copied('a', [10]);
      await copied('Big', [99]);
      await copied('c', [1]);
      List<String> names(List<BookStorage> l) => [for (final b in l) b.title];
      expect(names(await usage.listBooks()), ['Big', 'a', 'b', 'c']);
      expect(names(await usage.listBooks(offset: 1, limit: 2)), ['a', 'b']);
      expect(names(await usage.listBooks(offset: 3, limit: 2)), ['c']);
      expect(await usage.listBooks(offset: 9), isEmpty);
    });

    test(
      'sizes need no network: only the database and covers are read',
      () async {
        // Audio files do not exist on disk at all; stored sizes are used.
        final b = await copied('Ghost', [1234]);
        expect((await usage.bookUsage(b.id))!.ownedBytes, 1234);
      },
    );
  });
}
