import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import '../../steps/fake_timers.dart';
import 'book_source_contract.dart';
import 'playback_store_contract.dart';

const _hour = 3600 * 1000;

Future<PlaybackStoreFixture> Function() _fakeStore({
  required bool deferPositions,
}) => () async {
  final clock = FakeClock();
  var store = FakePlaybackStore(clock, {
    'a': 3 * _hour,
    'b': _hour,
  }, deferPositions: deferPositions);
  return PlaybackStoreFixture(
    store: store,
    bookId: 'a',
    otherBookId: 'b',
    durationMs: 3 * _hour,
    otherDurationMs: _hour,
    now: clock.now,
    passTime: clock.advance,
    reopen: () async => store = store.afterCrash(),
    dispose: () async {},
  );
};

/// The library store over an in-memory database. A reopen builds a new
/// [DriftProgressStore] over the same database without flushing the old one
/// (whose coalescing timer never fires here), which is what a restarted
/// process reads.
Future<PlaybackStoreFixture> _driftStore({
  void Function(LibraryRepository)? withRepo,
}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = LibraryDatabase(NativeDatabase.memory());
  final repo = DriftLibraryRepository(db);
  var now = DateTime(2026, 12, 9, 12);
  final stores = <DriftProgressStore>[];
  DriftProgressStore open() {
    final store = DriftProgressStore(
      db,
      clock: () => now,
      timers: FakeTimers().create,
    );
    stores.add(store);
    return store;
  }

  Future<String> book(String t, int ms) async => (await repo.createBook(
    NewBook(
      title: t,
      files: [
        NewBookFile(relativePath: '$t-1.mp3', durationMs: ms - ms ~/ 3),
        NewBookFile(relativePath: '$t-2.mp3', durationMs: ms ~/ 3),
      ],
    ),
  )).id;
  withRepo?.call(repo);
  final a = await book('a', 3 * _hour);
  final b = await book('b', _hour);
  return PlaybackStoreFixture(
    store: ProgressPlaybackStore(open()),
    bookId: a,
    otherBookId: b,
    durationMs: 3 * _hour,
    otherDurationMs: _hour,
    now: () => now,
    passTime: (d) => now = now.add(d),
    reopen: () async => ProgressPlaybackStore(open()),
    dispose: () async {
      for (final s in stores.reversed) {
        await s.close();
      }
      await db.close();
    },
  );
}

PlayableBook _fakeBook(
  String id,
  String title, {
  List<String> files = const ['z-part.mp3', 'a-part.mp3'],
  bool chapters = true,
}) => PlayableBook(
  id: id,
  title: title,
  author: 'Herbert',
  files: [
    for (var i = 0; i < files.length; i++)
      PlayableFile(
        index: i,
        location: '/b/$id/${files[i]}',
        duration: Duration(hours: i + 1),
      ),
  ],
  chapters: chapters
      ? const [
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
        ]
      : const [],
);

Future<BookSourceFixture> _fakeSource() async {
  final source = FakeBookSource()
    ..add(_fakeBook('n', 'Plain', files: ['only.mp3'], chapters: false))
    ..add(_fakeBook('e', 'Empty', files: []))
    ..add(_fakeBook('a', 'Dune'))
    ..add(_fakeBook('b', 'Other'))
    ..add(_fakeBook('c', 'C'), folder: 'f')
    ..add(_fakeBook('x', 'A'), folder: 'f')
    ..add(_fakeBook('y', 'B'), folder: 'f');
  return BookSourceFixture(
    source: source,
    bookId: 'a',
    nextId: 'b',
    noChaptersId: 'n',
    noFilesId: 'e',
    folderBooks: const ['c', 'x', 'y'],
    breakSecondFile: () => source.markMissing('a', {1}),
    dispose: source.dispose,
  );
}

Future<BookSourceFixture> _librarySource() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = LibraryDatabase(NativeDatabase.memory());
  final repo = DriftLibraryRepository(db);
  final onDisk = <String>{};
  Future<String> book(
    String title, {
    String? parentId,
    List<String> files = const ['z-part.mp3', 'a-part.mp3'],
    bool chapters = true,
  }) async {
    final created = await repo.createBook(
      NewBook(
        title: title,
        author: 'Herbert',
        parentId: parentId,
        files: [
          for (var i = 0; i < files.length; i++)
            NewBookFile(relativePath: files[i], durationMs: (i + 1) * _hour),
        ],
        chapters: chapters
            ? const [
                NewBookChapter(title: 'One', startMs: 0, endMs: _hour),
                NewBookChapter(title: 'Two', startMs: _hour, endMs: 3 * _hour),
              ]
            : const [],
      ),
    );
    for (final n in files) {
      onDisk.add('/root/Books/${created.id}/$n');
    }
    return created.id;
  }

  final plain = await book('Plain', files: ['only.mp3'], chapters: false);
  final empty = await book('Empty', files: []);
  // The shelf below comes before Dune, so Other is the last top-level book.
  final shelf = await repo.createFolder(title: 'Shelf');
  final dune = await book('Dune');
  await repo.createFolder(title: 'Between');
  final next = await book('Other');

  // The shelf in manual order C, A, B with a subfolder between A and B; its
  // parent holds Dune and Other after it.
  final bookA = await book('A', parentId: shelf.id);
  final bookB = await book('B', parentId: shelf.id);
  final bookC = await book('C', parentId: shelf.id);
  final sub = await repo.createFolder(title: 'Sub', parentId: shelf.id);
  await repo.reorder(shelf.id, [bookC, bookA, sub.id, bookB]);

  return BookSourceFixture(
    source: LibraryBookSource(
      repo,
      const StorageResolver(FixedStorageRoot('/root')),
      fileExists: (p) async => onDisk.contains(p),
    ),
    bookId: dune,
    nextId: next,
    noChaptersId: plain,
    noFilesId: empty,
    folderBooks: [bookC, bookA, bookB],
    breakSecondFile: () => onDisk.remove('/root/Books/$dune/a-part.mp3'),
    dispose: db.close,
  );
}

void main() {
  playbackStoreContract('FakePlaybackStore', _fakeStore(deferPositions: false));
  playbackStoreContract(
    'FakePlaybackStore (deferred positions)',
    _fakeStore(deferPositions: true),
  );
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

  group('LibraryBookSource', () {
    test('resolves files under the storage root', () async {
      final f = await _librarySource();
      final book = await f.source.open(f.bookId);
      expect(book.files.first.location, '/root/Books/${f.bookId}/z-part.mp3');
      await f.dispose();
    });
  });

  group('ProgressPlaybackStore', () {
    test('a deleted last played book is no longer last played', () async {
      late LibraryRepository repo;
      final f = await _driftStore(withRepo: (r) => repo = r);
      await f.store.recordPlayed(f.otherBookId);
      f.passTime(const Duration(seconds: 1));
      await f.store.recordPlayed(f.bookId);
      await repo.delete(f.bookId);
      expect(await f.store.lastPlayedBookId(), f.otherBookId);
      expect(await f.store.load(f.bookId), isNull);
      await f.dispose();
    });
  });
}
