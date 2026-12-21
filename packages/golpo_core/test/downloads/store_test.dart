import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

const _files = [
  NewDownloadFile(sizeBytes: 100, mimeType: 'audio/mpeg', sha256: 'ab'),
  NewDownloadFile(sizeBytes: 200, mimeType: 'audio/mpeg'),
  NewDownloadFile(sizeBytes: 300, mimeType: 'audio/mpeg'),
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late LibraryDatabase db;
  late FakeClock clock;
  late DriftDownloadStore store;

  setUp(() {
    db = LibraryDatabase(NativeDatabase.memory());
    clock = FakeClock(DateTime.utc(2026, 12, 1));
    store = DriftDownloadStore(db, clock: clock);
  });
  tearDown(() => db.close());

  Future<DownloadRecord> add(
    String id, {
    String? plugin,
    String? item,
    DownloadKind kind = DownloadKind.audiobook,
    String? target,
    List<NewDownloadFile> files = _files,
  }) => store.enqueue(
    id: id,
    kind: kind,
    bookId: 'book-$id',
    targetBookId: target,
    pluginId: plugin ?? 'p',
    itemId: item ?? 'i-$id',
    title: 'Title $id',
    author: 'Au',
    files: files,
    encryptionScheme: 'aes-256-ctr',
    metadataJson: '{"chapters":[]}',
  );

  Future<void> book(String id) => db
      .into(db.items)
      .insert(
        ItemsCompanion.insert(
          id: id,
          kind: ItemKind.book,
          title: 'B',
          addedAt: DateTime.utc(2026),
          sortOrder: const Value(0),
        ),
      );

  test(
    'enqueue stores the entry first in queue state with pending files',
    () async {
      final r = await add('a');
      expect(r.entry.state, DownloadEntryState.queued);
      expect(r.entry.kind, DownloadKind.audiobook);
      expect(r.entry.bookId, 'book-a');
      expect(r.entry.queueOrder, 1);
      expect(r.entry.enqueuedAt, DateTime.utc(2026, 12, 1));
      expect(r.entry.encryptionScheme, 'aes-256-ctr');
      expect(r.files.map((f) => f.ordinal), [0, 1, 2]);
      expect(r.files.map((f) => f.state).toSet(), {DownloadFileState.pending});
      expect(r.files.map((f) => f.sizeBytes), [100, 200, 300]);
      expect(r.files.first.sha256, 'ab');
      expect(r.files.last.sha256, isNull);
      expect(r.files.every((f) => f.bytesDone == 0 && f.attempts == 0), isTrue);
    },
  );

  test('queue is first in, first out and can be filtered', () async {
    await add('a');
    await add('b');
    await add('c');
    await store.update(
      'b',
      entry: const DownloadEntryPatch(state: DownloadEntryState.active),
    );
    expect((await store.queue()).map((e) => e.id), ['a', 'b', 'c']);
    expect(
      (await store.queue(states: {DownloadEntryState.queued})).map((e) => e.id),
      ['a', 'c'],
    );
    expect(await store.queue(states: {}), isEmpty);
    await store.delete('c');
    final d = await add('d');
    expect(d.entry.queueOrder, 3, reason: 'order grows from the highest left');
    expect((await store.queue()).map((e) => e.id), ['a', 'b', 'd']);
  });

  test('a new entry always goes after every live entry', () async {
    await add('a');
    await add('b');
    await store.delete('b');
    expect((await add('c')).entry.queueOrder, 2);
  });

  test('find by id and by book; missing is null', () async {
    await add('a');
    expect((await store.find('a'))!.entry.title, 'Title a');
    expect((await store.findByBook('book-a'))!.entry.id, 'a');
    expect(await store.find('zz'), isNull);
    expect(await store.findByBook('zz'), isNull);
  });

  test('findOpenByTitle skips finished entries', () async {
    await add('a', plugin: 'p', item: 'same');
    await add('b', plugin: 'p', item: 'same');
    await add('c', plugin: 'q', item: 'same');
    await store.update(
      'a',
      entry: DownloadEntryPatch(
        state: DownloadEntryState.finished,
        finishedAt: Patch.set(DateTime.utc(2026, 12, 2)),
      ),
    );
    expect((await store.findOpenByTitle('p', 'same')).map((e) => e.id), ['b']);
    expect(await store.findOpenByTitle('p', 'none'), isEmpty);
    expect(
      (await store.find('a'))!.entry.finishedAt,
      DateTime.utc(2026, 12, 2),
    );
  });

  test('update changes entry and files together and stamps the time', () async {
    await add('a');
    clock.advance(const Duration(minutes: 5));
    final r = await store.update(
      'a',
      entry: const DownloadEntryPatch(
        state: DownloadEntryState.needsAttention,
        stateReason: Patch.set('auth-required'),
        attentionFix: Patch.set('sign-in'),
        cellularOnce: true,
      ),
      files: const [
        DownloadFilePatch(
          0,
          state: DownloadFileState.complete,
          bytesDone: 100,
          etag: Patch.set('"e1"'),
          lastModified: Patch.set('Mon'),
        ),
        DownloadFilePatch(
          1,
          state: DownloadFileState.failed,
          attempts: 5,
          errorCode: Patch.set('network'),
        ),
      ],
    );
    expect(r.entry.state, DownloadEntryState.needsAttention);
    expect(r.entry.stateReason, 'auth-required');
    expect(r.entry.attentionFix, 'sign-in');
    expect(r.entry.cellularOnce, isTrue);
    expect(r.entry.updatedAt, DateTime.utc(2026, 12, 1, 0, 5));
    expect(r.files[0].state, DownloadFileState.complete);
    expect(r.files[0].etag, '"e1"');
    expect(r.files[0].lastModified, 'Mon');
    expect(r.files[0].bytesDone, 100);
    expect(r.files[1].attempts, 5);
    expect(r.files[1].errorCode, 'network');
    expect(r.files[2].state, DownloadFileState.pending);
    expect(r.files[2].updatedAt, DateTime.utc(2026, 12, 1));

    final cleared = await store.update(
      'a',
      entry: const DownloadEntryPatch(
        state: DownloadEntryState.queued,
        stateReason: Patch.set(null),
        attentionFix: Patch.set(null),
      ),
      files: const [DownloadFilePatch(1, errorCode: Patch.set(null))],
    );
    expect(cleared.entry.stateReason, isNull);
    expect(cleared.entry.attentionFix, isNull);
    expect(cleared.entry.cellularOnce, isTrue, reason: 'not in the patch');
    expect(cleared.files[1].errorCode, isNull);
    expect(cleared.files[1].attempts, 5, reason: 'not in the patch');
  });

  test('a patch naming a missing file changes nothing at all', () async {
    await add('a');
    clock.advance(const Duration(minutes: 1));
    await expectLater(
      store.update(
        'a',
        entry: const DownloadEntryPatch(state: DownloadEntryState.active),
        files: const [
          DownloadFilePatch(0, state: DownloadFileState.transferring),
          DownloadFilePatch(9, state: DownloadFileState.complete),
        ],
      ),
      throwsStateError,
    );
    final r = (await store.find('a'))!;
    expect(r.entry.state, DownloadEntryState.queued);
    expect(r.entry.updatedAt, DateTime.utc(2026, 12, 1));
    expect(r.files[0].state, DownloadFileState.pending);
  });

  test('update of a missing entry throws', () async {
    await expectLater(
      store.update(
        'zz',
        entry: const DownloadEntryPatch(state: DownloadEntryState.paused),
      ),
      throwsStateError,
    );
  });

  test('a failing enqueue leaves no entry and no files behind', () async {
    await add('a');
    // Same book id: the entry insert fails, nothing else is written.
    await expectLater(
      store.enqueue(
        id: 'other',
        kind: DownloadKind.audiobook,
        bookId: 'book-a',
        pluginId: 'p',
        itemId: 'x',
        title: 't',
        files: _files,
      ),
      throwsStateError,
    );
    expect(await store.find('other'), isNull);
    expect(await store.queue(), hasLength(1));
    expect(
      (await db
              .customSelect('SELECT COUNT(*) AS n FROM download_files')
              .getSingle())
          .read<int>('n'),
      3,
    );
  });

  test('enqueue rejects no files and an audiobook with a target', () async {
    await expectLater(add('a', files: const []), throwsStateError);
    await book('b1');
    await expectLater(add('a', target: 'b1'), throwsStateError);
    expect(await store.queue(), isEmpty);
  });

  test(
    'a text entry keeps its target book; deleting the book removes it',
    () async {
      await book('b1');
      await book('b2');
      final t = await add('t', kind: DownloadKind.text, target: 'b1');
      expect(t.entry.targetBookId, 'b1');
      await add('u', kind: DownloadKind.text, target: 'b2');
      await add('audio');
      await db.customStatement('PRAGMA foreign_keys = ON');
      await db.customStatement("DELETE FROM items WHERE id = 'b1'");
      expect(await store.find('t'), isNull);
      expect(await store.files('t'), isEmpty);
      expect((await store.queue()).map((e) => e.id), ['u', 'audio']);
    },
  );

  test(
    'an audiobook entry needs no library book and survives book deletes',
    () async {
      await book('b1');
      await add('audio');
      await db.customStatement("DELETE FROM items WHERE id = 'b1'");
      expect(await store.find('audio'), isNotNull);
    },
  );

  test('delete removes the files with the entry', () async {
    await add('a');
    expect(await store.delete('a'), isTrue);
    expect(await store.delete('a'), isFalse);
    expect(await store.files('a'), isEmpty);
  });

  test('the queue survives closing and reopening the database file', () async {
    final dir = Directory.systemTemp.createTempSync('golpo_dl_store_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/l.sqlite');
    var d = LibraryDatabase(NativeDatabase(file));
    var s = DriftDownloadStore(d, clock: clock);
    await s.enqueue(
      id: 'a',
      kind: DownloadKind.audiobook,
      bookId: 'book-a',
      pluginId: 'p',
      itemId: 'i',
      title: 'T',
      files: _files,
    );
    await s.update(
      'a',
      entry: const DownloadEntryPatch(state: DownloadEntryState.active),
      files: const [
        DownloadFilePatch(
          0,
          state: DownloadFileState.transferring,
          bytesDone: 60,
          etag: Patch.set('"x"'),
        ),
      ],
    );
    await d.close();
    d = LibraryDatabase(NativeDatabase(file));
    s = DriftDownloadStore(d, clock: clock);
    final r = (await s.find('a'))!;
    expect(r.entry.state, DownloadEntryState.active);
    expect(r.files[0].bytesDone, 60);
    expect(r.files[0].etag, '"x"');
    expect(r.files, hasLength(3));
    await d.close();
  });
}
