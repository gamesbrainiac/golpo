// Removing the details of a removed plugin (task 3.4 of complete-book-details,
// design D9): the number of books beforehand, and cover files that nothing
// uses any more, deleted only inside the covers folder.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/delete_test_world.dart';

const _plugin = DetailSource.plugin('org.example.meta');

void main() {
  late DeleteWorld world;
  late PluginDetailsCleanup cleanup;

  setUp(() async {
    world = await DeleteWorld.create();
    cleanup = PluginDetailsCleanup(
      repository: world.repo,
      resolver: const StorageResolver(FixedStorageRoot(deleteTestRoot)),
      fileSystem: world.fs,
    );
  });
  tearDown(() => world.close());

  Future<String> filled(String title, String cover) async {
    final book = await world.addBook(title);
    world.mem.addFile('$deleteTestRoot/$cover', [1]);
    await world.repo.fillMissingDetails(
      book.id,
      author: 'P',
      coverPath: cover,
      details: const BookDetailValues(publisher: 'P'),
      source: _plugin,
    );
    return book.id;
  }

  test(
    'counts the books with details of the plugin, nothing otherwise',
    () async {
      expect(await cleanup.books('org.example.meta'), 0);
      await filled('A', 'Covers/a.jpg');
      await filled('B', 'Covers/b.jpg');
      await world.addBook('C');
      expect(await cleanup.books('org.example.meta'), 2);
      expect(await cleanup.books('org.example.other'), 0);
    },
  );

  test('deletes the covers nothing uses, keeps the user\'s values', () async {
    final a = await filled('A', 'Covers/a.jpg');
    await world.repo.updateBookDetails(a, publisher: const FieldChange('Mine'));
    await filled('B', 'Covers/b.jpg');

    final result = await cleanup.remove('org.example.meta');

    expect(result.coversDeleted, 2);
    expect(result.coversLeft, 0);
    expect(world.fileExists('Covers/a.jpg'), isFalse);
    expect(world.fileExists('Covers/b.jpg'), isFalse);
    expect(await cleanup.books('org.example.meta'), 0);
    final m = (await world.repo.getMetadata(a))!;
    expect(m.publisher.value, 'Mine');
    expect(m.author.value, isNull);
    expect(m.author.isCleared, isFalse);
  });

  test('keeps a cover file another book uses', () async {
    await filled('A', 'Covers/a.jpg');
    final other = await world.addBook('Other');
    await world.db.customStatement(
      'UPDATE items SET cover_path = ? WHERE id = ?',
      ['Covers/a.jpg', other.id],
    );
    final result = await cleanup.remove('org.example.meta');
    expect(result.coversDeleted, 0);
    expect(world.fileExists('Covers/a.jpg'), isTrue);
  });

  test('never deletes a file outside the covers folder', () async {
    await filled('A', 'Books/x/a.mp3');
    final result = await cleanup.remove('org.example.meta');
    expect(result.coversDeleted, 0);
    expect(result.coversLeft, 1);
    expect(world.fileExists('Books/x/a.mp3'), isTrue);
  });
}
