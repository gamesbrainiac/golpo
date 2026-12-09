import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo-db-');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  ProviderContainer container(Directory root) {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        storageRootProvider.overrideWith(
          (_) async => AppStorageRoot(root.path),
        ),
        // The first frame has long gone in a plain test.
        firstFrameProvider.overrideWith((_) async {}),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('the database file is golpo_library.sqlite in the storage root', () {
    expect(
      AppStorageRoot(dir.path).databasePath,
      '${dir.path}/golpo_library.sqlite',
    );
  });

  test('opens a file database on a background isolate that persists', () async {
    final first = container(dir);
    final repo = await first.read(libraryRepositoryProvider.future);
    await repo.createFolder(title: 'Sci-fi');
    first.dispose();

    final second = container(dir);
    final again = await second.read(libraryRepositoryProvider.future);
    final children = await again.listChildren(null);
    expect(children.map((i) => i.title), ['Sci-fi']);
    expect(File('${dir.path}/golpo_library.sqlite').existsSync(), isTrue);
  });

  test('an unreadable database file is an error state, not a crash', () async {
    File('${dir.path}/golpo_library.sqlite')
        .writeAsStringSync('this is not a database' * 100);
    final c = container(dir);
    await expectLater(
      c.read(libraryDatabaseProvider.future),
      throwsA(isA<LibraryOpenException>()),
    );
    expect(c.read(libraryDatabaseProvider).hasError, isTrue);
  });

  test('a storage root that is not the app root is refused', () async {
    final c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        storageRootProvider.overrideWith(
          (_) async => const FixedStorageRoot('/x'),
        ),
        firstFrameProvider.overrideWith((_) async {}),
      ],
    );
    addTearDown(c.dispose);
    await expectLater(
      c.read(libraryDatabaseProvider.future),
      throwsA(isA<StateError>()),
    );
  });
}
