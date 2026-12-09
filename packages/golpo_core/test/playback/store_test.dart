import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import '../steps/fake_timers.dart';
import 'book_source_contract.dart';
import 'playback_store_contract.dart';

const _hour = 3600 * 1000;

Future<PlaybackStoreFixture> _fakeStore() async {
  final clock = FakeClock();
  return PlaybackStoreFixture(
    store: FakePlaybackStore(clock, {'a': 3 * _hour, 'b': _hour}),
    bookId: 'a',
    otherBookId: 'b',
    durationMs: 3 * _hour,
    passTime: clock.advance,
    dispose: () async {},
  );
}

Future<PlaybackStoreFixture> _driftStore() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = LibraryDatabase(NativeDatabase.memory());
  final repo = DriftLibraryRepository(db);
  var now = DateTime(2026, 12, 9, 12);
  final progress = DriftProgressStore(
    db,
    clock: () => now,
    timers: FakeTimers().create,
  );
  Future<String> book(String t) async => (await repo.createBook(
    NewBook(
      title: t,
      files: [
        NewBookFile(relativePath: '$t-1.mp3', durationMs: 2 * _hour),
        NewBookFile(relativePath: '$t-2.mp3', durationMs: _hour),
      ],
    ),
  )).id;
  final a = await book('a');
  final b = await book('b');
  return PlaybackStoreFixture(
    store: ProgressPlaybackStore(progress),
    bookId: a,
    otherBookId: b,
    durationMs: 3 * _hour,
    passTime: (d) => now = now.add(d),
    dispose: () async {
      await progress.close();
      await db.close();
    },
  );
}

Future<BookSourceFixture> _fakeSource() async {
  final source = FakeBookSource();
  PlayableBook book(String id, String title) => PlayableBook(
    id: id,
    title: title,
    author: 'Herbert',
    files: const [
      PlayableFile(
        index: 0,
        location: '/b/0.mp3',
        duration: Duration(hours: 1),
      ),
      PlayableFile(
        index: 1,
        location: '/b/1.mp3',
        duration: Duration(hours: 2),
      ),
    ],
    chapters: const [
      PlayableChapter(
        index: 0,
        title: 'One',
        start: Duration.zero,
        end: Duration(hours: 1),
      ),
      PlayableChapter(
        index: 1,
        title: 'Two',
        start: Duration(hours: 1),
        end: Duration(hours: 3),
      ),
    ],
  );
  source
    ..add(book('a', 'Dune'))
    ..add(book('b', 'Other'));
  return BookSourceFixture(
    source: source,
    bookId: 'a',
    nextId: 'b',
    breakSecondFile: () => source.markMissing('a', {1}),
    dispose: () async {},
  );
}

Future<BookSourceFixture> _librarySource() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = LibraryDatabase(NativeDatabase.memory());
  final repo = DriftLibraryRepository(db);
  NewBook nb(String title) => NewBook(
    title: title,
    author: 'Herbert',
    files: const [
      NewBookFile(relativePath: 'p1.mp3', durationMs: _hour),
      NewBookFile(relativePath: 'p2.mp3', durationMs: 2 * _hour),
    ],
    chapters: const [
      NewBookChapter(title: 'One', startMs: 0, endMs: _hour),
      NewBookChapter(title: 'Two', startMs: _hour, endMs: 3 * _hour),
    ],
  );
  final dune = await repo.createBook(nb('Dune'));
  await repo.createFolder(title: 'Between');
  final next = await repo.createBook(nb('Other'));
  final onDisk = <String>{
    for (final id in [dune.id, next.id])
      for (final n in ['p1.mp3', 'p2.mp3']) '/root/Books/$id/$n',
  };
  return BookSourceFixture(
    source: LibraryBookSource(
      repo,
      const StorageResolver(FixedStorageRoot('/root')),
      fileExists: (p) async => onDisk.contains(p),
    ),
    bookId: dune.id,
    nextId: next.id,
    breakSecondFile: () => onDisk.remove('/root/Books/${dune.id}/p2.mp3'),
    dispose: db.close,
  );
}

void main() {
  playbackStoreContract('FakePlaybackStore', _fakeStore);
  playbackStoreContract('ProgressPlaybackStore', _driftStore);
  bookSourceContract('FakeBookSource', _fakeSource);
  bookSourceContract('LibraryBookSource', _librarySource);

  test(
    'FakeBookSource.setAvailable notifies watchers (download progress)',
    () async {
      final source = FakeBookSource()
        ..add(
          const PlayableBook(
            id: 'd',
            title: 'D',
            files: [
              PlayableFile(index: 0, location: '/d/0', duration: Duration.zero),
              PlayableFile(index: 1, location: '/d/1', duration: Duration.zero),
            ],
          ),
          available: {0},
        );
      final seen = <Set<int>>[];
      final sub = source.watchAvailableFiles('d').listen(seen.add);
      await Future<void>.delayed(Duration.zero);
      source.setAvailable('d', {0, 1});
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(seen, [
        {0},
        {0, 1},
      ]);
    },
  );

  test(
    'LibraryBookSource resolves files and cover under the storage root',
    () async {
      final f = await _librarySource();
      final book = await f.source.open(f.bookId);
      expect(book.files.first.location, '/root/Books/${f.bookId}/p1.mp3');
      await f.dispose();
    },
  );
}
