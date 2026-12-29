// Import-time enrichment (task 8.7 of add-plugin-runtime, design W10): the
// service against a real library database and a fake metadata lookup.
import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

void main() {
  late EnrichmentRig rig;

  setUp(() async => rig = await EnrichmentRig.open(pluginIds: ['a', 'b']));
  tearDown(() async {
    await rig.service.whenIdle();
    await rig.close();
  });

  test('the threshold is 0.8', () => expect(metadataAutoApplyConfidence, 0.8));

  test('a confident match fills the empty author, keeps the title and '
      'stores every candidate field', () async {
    rig.answer = [
      candidateOf(
        'Dracula',
        'Bram Stoker',
        0.9,
        length: const Duration(hours: 10),
        description: 'About Dracula',
      ),
    ];
    final book = await rig.addBook('dracula');
    await rig.lookUp(book.id);
    final after = await rig.book(book.id);
    expect(after.author, 'Bram Stoker');
    expect(after.title, 'dracula');
    final record = (await rig.store.load(book.id, 'a'))!;
    expect(record.state, EnrichmentState.applied);
    expect(record.candidates.single, rig.answer.single);
    // A match by length from the first plugin was enough.
    expect(rig.calls.map((c) => c.$1), ['a']);
    expect(rig.calls.single.$2.title, 'dracula');
    expect(rig.calls.single.$2.authors, isEmpty);
  });

  test(
    'an embedded author is kept and only title and author are sent',
    () async {
      rig.answer = [candidateOf('Dracula', 'B. Stoker', 0.95)];
      final book = await rig.importBook('dracula', author: 'Bram Stoker');
      await rig.service.whenIdle();
      expect((await rig.book(book.id)).author, 'Bram Stoker');
      final query = rig.calls.first.$2;
      expect(query.authors, ['Bram Stoker']);
      expect(query.isbn, isNull);
      expect(query.asin, isNull);
    },
  );

  test('below the threshold the book is unchanged and up to 10 candidates '
      'are kept for choice, then the next plugin is asked', () async {
    rig.answer = [
      for (var i = 0; i < 12; i++)
        candidateOf('T$i', 'A', 0.1 + i * 0.05, id: 'c$i'),
    ];
    final book = await rig.importBook('dracula');
    await rig.service.whenIdle();
    expect((await rig.book(book.id)).author, isNull);
    final record = (await rig.store.load(book.id, 'a'))!;
    expect(record.state, EnrichmentState.needsChoice);
    expect(record.candidates, hasLength(10));
    expect(record.candidates.first.confidence, closeTo(0.65, 1e-9));
    expect(rig.calls.map((c) => c.$1), ['a', 'b']);
  });

  test('no candidates is noMatch', () async {
    final book = await rig.importBook('dracula');
    await rig.service.whenIdle();
    expect(
      (await rig.store.load(book.id, 'a'))!.state,
      EnrichmentState.noMatch,
    );
  });

  test('books are looked up one at a time, in order', () async {
    final gate = rig.gate = Completer<void>();
    final first = await rig.library.createBook(const NewBook(title: 'one'));
    final second = await rig.library.createBook(const NewBook(title: 'two'));
    rig.service.afterImport([first.id, second.id, first.id]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // Only the first plugin of the first book is in flight.
    expect(rig.calls.map((c) => c.$2.title), ['one']);
    expect(rig.service.pendingCount, 1);
    gate.complete();
    await rig.service.whenIdle();
    expect(rig.calls.map((c) => '${c.$1}:${c.$2.title}'), [
      'a:one',
      'b:one',
      'a:two',
      'b:two',
    ]);
  });

  test('a failed lookup is recorded as unavailable and not retried', () async {
    rig.offline = true;
    final book = await rig.importBook('dracula', author: 'Bram Stoker');
    await rig.service.whenIdle();
    expect(
      (await rig.store.load(book.id, 'a'))!.state,
      EnrichmentState.unavailable,
    );
    expect(rig.errors, isEmpty);
    expect(rig.calls, hasLength(2)); // each plugin once
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(rig.calls, hasLength(2));
    expect((await rig.book(book.id)).author, 'Bram Stoker');
  });

  test('a throwing lookup leaves the book as imported', () async {
    rig.throwing = StateError('boom');
    final book = await rig.importBook('dracula');
    await rig.service.whenIdle();
    expect(
      (await rig.store.load(book.id, 'b'))!.state,
      EnrichmentState.unavailable,
    );
    expect(rig.errors, isEmpty);
  });

  test(
    'a rate-limited answer skips that plugin for the rest of the queue',
    () async {
      rig.fail = GatewayErrorCode.rateLimited;
      final first = await rig.importBook('one');
      final second = await rig.importBook('two');
      await rig.service.whenIdle();
      expect(rig.calls.map((c) => '${c.$1}:${c.$2.title}'), ['a:one', 'b:one']);
      expect(await rig.store.load(second.id, 'a'), isNull);
      expect(first.id, isNot(second.id));
    },
  );

  test('the user\'s edit made while the lookup runs wins', () async {
    final gate = rig.gate = Completer<void>();
    rig.answer = [candidateOf('Dracula', 'Bram Stoker', 0.95)];
    final book = await rig.importBook('dracula');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await rig.db.customStatement('UPDATE items SET author = ? WHERE id = ?', [
      'Stoker',
      book.id,
    ]);
    gate.complete();
    await rig.service.whenIdle();
    expect((await rig.book(book.id)).author, 'Stoker');
  });

  test('books acquired through a plugin and replaced or missing books are '
      'not looked up', () async {
    final acquired = await rig.library.createBook(
      const NewBook(title: 'bought', sourceId: 'org.example.store'),
    );
    rig.service.afterImport([acquired.id, 'no-such-book']);
    await rig.service.whenIdle();
    expect(rig.calls, isEmpty);
  });

  test('no enabled metadata plugin: nothing is called or recorded', () async {
    rig.plugins.ids = [];
    final book = await rig.importBook('dracula');
    await rig.service.whenIdle();
    expect(rig.calls, isEmpty);
    expect(await rig.store.load(book.id, 'a'), isNull);
  });

  test('afterImport returns before any lookup starts', () async {
    final book = await rig.library.createBook(const NewBook(title: 'x'));
    rig.service.afterImport([book.id]);
    expect(rig.calls, isEmpty);
    await rig.service.whenIdle();
    expect(rig.calls, isNotEmpty);
  });

  test('rows go with their book and with their plugin', () async {
    rig.answer = [candidateOf('Dracula', 'Bram Stoker', 0.3)];
    final book = await rig.importBook('dracula');
    await rig.service.whenIdle();
    expect(await rig.store.load(book.id, 'a'), isNotNull);
    await rig.store.deleteForPlugin('a');
    expect(await rig.store.load(book.id, 'a'), isNull);
    expect(await rig.store.load(book.id, 'b'), isNotNull);
    await rig.db.customStatement('PRAGMA foreign_keys = ON');
    await rig.library.delete(book.id);
    expect(await rig.store.load(book.id, 'b'), isNull);
  });

  test('fillMissingDetails is a compare-and-set', () async {
    final book = await rig.library.createBook(const NewBook(title: 't'));
    expect(
      await rig.library.fillMissingDetails(
        book.id,
        author: ' A ',
        coverPath: 'Covers/${book.id}.jpg',
      ),
      {MissingDetail.author, MissingDetail.cover},
    );
    expect(
      await rig.library.fillMissingDetails(
        book.id,
        author: 'B',
        coverPath: 'Covers/other.jpg',
      ),
      isEmpty,
    );
    final after = await rig.book(book.id);
    expect(after.author, 'A');
    expect(after.coverPath, 'Covers/${book.id}.jpg');
    expect(after.title, 't');
    expect(
      await rig.library.fillMissingDetails('missing', author: 'x'),
      isEmpty,
    );
  });
}
