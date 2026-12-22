/// `DownloadBookSource` and the switch to the library at hand-off (task
/// 3.15): the shared `BookSource` contract, then the download behaviour on a
/// real manager, store, hand-off handler and engine.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import '../playback/store/book_source_contract.dart';
import '../support/download_playback_rig.dart';

const _hour = Duration(hours: 1);
const _book = 'Book';

Duration _s(int s) => Duration(seconds: s);

PlayableBook _libraryBook(String id, String title, {int files = 1}) =>
    PlayableBook(
      id: id,
      title: title,
      author: 'Herbert',
      files: [
        for (var i = 0; i < files; i++)
          PlayableFile(
            index: i,
            location: '/library/$id/$i.mp3',
            duration: _hour,
          ),
      ],
    );

/// Dune and Plain are downloads with every file complete (their hand-off
/// never answers, so they stay downloads); the rest are library books. A
/// download sits in no folder: the library answers `nextBookId` for the
/// folder it will land in, which the fixture's library places before B.
Future<BookSourceFixture> _contractFixture() async {
  final rig = DownloadPlaybackRig(stuckHandoff: true, withHandover: false);
  final dune = await rig.enqueue(
    'Dune',
    files: 2,
    author: 'Herbert',
    lengths: const [_hour, Duration(hours: 2)],
    names: const ['z-part.mp3', 'a-part.mp3'],
    chapters: const [
      PlayableChapter(index: 0, title: 'One', start: Duration.zero, end: _hour),
      PlayableChapter(
        index: 1,
        title: 'Two',
        start: _hour,
        end: Duration(hours: 3),
      ),
    ],
  );
  final plain = await rig.enqueue(
    'Plain',
    files: 1,
    author: 'Herbert',
    names: const ['only.mp3'],
  );
  await rig.completeFile('Plain', 0);
  await rig.completeFile('Dune', 0);
  await rig.completeFile('Dune', 1);
  rig.library
    ..add(const PlayableBook(id: 'e', title: 'Empty', files: []))
    ..order.add(dune)
    ..add(_libraryBook('b', 'Other'))
    ..add(_libraryBook('c', 'C'), folder: 'f')
    ..add(_libraryBook('x', 'A'), folder: 'f')
    ..add(_libraryBook('y', 'B'), folder: 'f');
  return BookSourceFixture(
    source: rig.source,
    bookId: dune,
    nextId: 'b',
    noChaptersId: plain,
    noFilesId: 'e',
    folderBooks: const ['c', 'x', 'y'],
    breakSecondFile: () => unawaited(rig.mem.delete(rig.staged('Dune', 1))),
    dispose: rig.close,
  );
}

/// Collects a watch of [bookId].
final class _Watched {
  _Watched(Stream<Set<int>> stream) {
    _sub = stream.listen(
      sets.add,
      onError: errors.add,
      onDone: () => done = true,
    );
  }

  late final StreamSubscription<Set<int>> _sub;
  final List<Set<int>> sets = [];
  final List<Object> errors = [];
  bool done = false;

  Future<void> cancel() => _sub.cancel();
}

Matcher _stopped(BookSourceFailure failure, DownloadStop stop) =>
    isA<BookSourceException>()
        .having((e) => e.failure, 'failure', failure)
        .having((e) => e.downloadStop, 'downloadStop', stop);

DownloadPlaybackRig? _current;

/// The rig of the running test (closed after it).
DownloadPlaybackRig get rig => _current!;
set rig(DownloadPlaybackRig value) => _current = value;

void main() {
  bookSourceContract('DownloadBookSource', _contractFixture);

  tearDown(() async {
    await _current?.close();
    _current = null;
  });

  Future<String> threeFiles({DownloadPlaybackRig? using}) async {
    rig = using ?? DownloadPlaybackRig();
    return rig.enqueue(_book);
  }

  /// Loads, seeks to 0:02 before the end of file [index] and plays.
  Future<void> playNearEndOf(String id, int index) async {
    await rig.engine.load(id);
    final t = rig.state.timeline!;
    await rig.engine.seek(t.fileStart(index) + t.fileDuration(index) - _s(2));
    await rig.engine.play();
    await rig.advance(Duration.zero);
  }

  group('opening', () {
    test('every file in order at its staged path, known lengths', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      final book = await rig.source.open(id);
      expect(book.title, _book);
      expect(book.author, 'Author');
      expect(book.files.map((f) => f.location), [
        for (var i = 0; i < 3; i++) rig.staged(_book, i),
      ]);
      expect(book.files.map((f) => f.duration), List.filled(3, rigFileLength));
    });

    test('without metadata the lengths are unknown (zero)', () async {
      rig = DownloadPlaybackRig();
      final id = await rig.enqueue(_book, knownLengths: false);
      await rig.completeFile(_book, 0);
      final book = await rig.source.open(id);
      expect(book.files.map((f) => f.duration), List.filled(3, Duration.zero));
      await rig.engine.load(id);
      expect(rig.state.totalIsPartial, isTrue);
    });

    test('an incomplete file is not missing; a complete one gone is', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      await rig.source.open(id);
      await rig.mem.delete(rig.staged(_book, 0));
      await expectLater(
        rig.source.open(id),
        throwsA(
          isA<BookSourceException>().having(
            (e) => e.missingIndexes,
            'missing',
            [0],
          ),
        ),
      );
    });

    test('a .part file is never available', () async {
      final id = await threeFiles();
      await rig.progress(_book, 0, 900);
      rig.mem.addFile('${rig.staged(_book, 0)}.part', [1]);
      expect(await rig.source.watchAvailableFiles(id).first, isEmpty);
    });

    test('a decrypting file is not available until it is staged', () async {
      rig = DownloadPlaybackRig();
      final id = await rig.enqueue(_book);
      final entryId = rig.downloads.idOf(_book);
      await rig.observed.update(
        entryId,
        files: const [
          DownloadFilePatch(0, state: DownloadFileState.decrypting),
        ],
      );
      expect(await rig.source.watchAvailableFiles(id).first, isEmpty);
    });
  });

  group('watching', () {
    test('files become available in order', () async {
      final id = await threeFiles();
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      await rig.completeFile(_book, 0);
      await rig.completeFile(_book, 1);
      expect(w.sets, [
        <int>{},
        {0},
        {0, 1},
      ]);
      expect(w.errors, isEmpty);
      await w.cancel();
    });

    test('a file out of order is reported as it is', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      // A file adopted out of order (the reconciler finds it staged).
      rig.mem.addFile(rig.staged(_book, 2), [2]);
      await rig.observed.update(
        rig.downloads.idOf(_book),
        files: const [DownloadFilePatch(2, state: DownloadFileState.complete)],
      );
      await rig.settle();
      expect(w.sets.last, {0, 2});
      await rig.engine.load(id);
      // The player holds only the leading complete files.
      expect(rig.state.availability!.playableFiles, 1);
      await w.cancel();
    });

    test('progress re-emits the unchanged set, throttled', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      for (var i = 1; i <= 12; i++) {
        await rig.progress(_book, 1, i * 10);
      }
      expect(w.sets.every((s) => s.length == 1 && s.contains(0)), isTrue);
      // One first report, then at most one per playbackProgressInterval.
      expect(w.sets.length, inInclusiveRange(3, 4));
      await w.cancel();
    });

    test('a running download never shows stalled', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      await playNearEndOf(id, 0);
      await rig.advance(_s(2));
      expect(rig.state.status, PlaybackStatus.waiting);
      for (var i = 1; i <= 40; i++) {
        await rig.progress(_book, 1, i * 10);
      }
      expect(rig.state.stalled, isFalse);
      expect(rig.state.status, PlaybackStatus.waiting);
    });

    test('pause is no error: the wait stalls, resume continues', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      await playNearEndOf(id, 0);
      await rig.advance(_s(2));
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      expect(await rig.downloads.pause(_book), isTrue);
      await rig.settle();
      await rig.advance(PlaybackLimits.waitingStallTimeout);
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.state.stalled, isTrue);
      expect(w.errors, isEmpty);
      expect(w.done, isFalse);
      await rig.downloads.manager.resume(rig.downloads.idOf(_book));
      await rig.settle();
      await rig.completeFile(_book, 1);
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, rigFileLength + _s(1));
      await w.cancel();
    });

    test('cancel errors with cancelled and closes', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      await rig.downloads.manager.cancel(rig.downloads.idOf(_book));
      await rig.settle();
      expect(w.errors, [
        _stopped(BookSourceFailure.unknownBook, DownloadStop.cancelled),
      ]);
      expect(w.done, isTrue);
      expect(rig.mem.filesUnder('/downloads'), isEmpty);
    });

    test('a failure into needs-attention errors with failed', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      rig.downloads.engine.fail(
        rig.downloads.transferOf(_book, 1),
        TransferFailureKind.notFound,
      );
      await rig.settle();
      expect(
        w.errors.single,
        _stopped(BookSourceFailure.missingFiles, DownloadStop.failed),
      );
      expect((w.errors.single as BookSourceException).missingIndexes, [1, 2]);
      expect(w.done, isTrue);
      // A new watch of an entry still needing attention fails again.
      final again = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      expect(again.sets, [
        {0},
      ]);
      expect(again.errors, hasLength(1));
    });

    test('removal of the rows errors like a cancel', () async {
      final id = await threeFiles();
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      await rig.observed.delete(rig.downloads.idOf(_book));
      await rig.settle();
      expect(w.errors, [
        _stopped(BookSourceFailure.unknownBook, DownloadStop.cancelled),
      ]);
    });

    test('the player plays on, then stops with the cancel', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      await rig.engine.load(id);
      await rig.engine.play();
      await rig.advance(_s(5));
      await rig.downloads.manager.cancel(rig.downloads.idOf(_book));
      await rig.settle();
      await rig.advance(_s(5));
      expect(rig.state.status, PlaybackStatus.playing);
      await rig.advance(rigFileLength);
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.downloadStop, DownloadStop.cancelled);
      expect(
        DownloadPlaybackStrings.forStop(rig.state.error!.downloadStop!),
        'Download cancelled',
      );
    });

    test('dispose closes listeners without an error', () async {
      final id = await threeFiles();
      final w = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      await rig.source.dispose();
      await rig.settle();
      expect(w.done, isTrue);
      expect(w.errors, isEmpty);
      final late = _Watched(rig.source.watchAvailableFiles(id));
      await rig.settle();
      expect(late.done, isTrue);
    });

    test('a second source for the same entry follows it too', () async {
      final id = await threeFiles();
      final other = DownloadBookSource(
        store: rig.observed,
        changes: rig.observed.changes,
        paths: rig.paths,
        fileSystem: rig.mem,
        clock: rig.clock,
      );
      final a = _Watched(rig.source.watchAvailableFiles(id));
      final b = _Watched(other.watchAvailableFiles(id));
      final c = _Watched(other.watchAvailableFiles(id));
      await rig.settle();
      await rig.completeFile(_book, 0);
      for (final w in [a, b, c]) {
        expect(w.sets.last, {0});
      }
      await c.cancel();
      await rig.completeFile(_book, 1);
      expect(b.sets.last, {0, 1});
      expect(c.sets.last, {0});
      await other.dispose();
      expect(a.done, isFalse);
      await a.cancel();
    });
  });

  group('the switch at hand-off', () {
    /// What the player points at, and whether each of those files exists.
    Map<String, bool> pointedAt() => {
      for (final s in rig.backend.sources)
        s.location:
            rig.mem.lengthOf(s.location) != null ||
            s.location.startsWith('/library/'),
    };

    test('mid-file: same position, library copy, staged deleted', () async {
      final id = await threeFiles();
      final atCommit = <Map<String, bool>>[];
      final beforeDelete = <Map<String, bool>>[];
      rig
        ..onCommit = ((_) => atCommit.add(pointedAt()))
        ..beforeDelete = ((_) => beforeDelete.add(pointedAt()));
      await rig.completeFile(_book, 0);
      await rig.engine.load(id);
      await rig.engine.play();
      await rig.advance(const Duration(minutes: 3));
      await rig.completeFile(_book, 1);
      await rig.completeFile(_book, 2);
      await rig.advance(_s(1));
      // Before the switch the player read staged files that existed; after
      // it, and before the library deleted them, only the library copy.
      expect(atCommit.single.keys, everyElement(startsWith('/downloads/')));
      expect(atCommit.single.values, everyElement(isTrue));
      expect(beforeDelete.single.keys, [
        for (var i = 0; i < 3; i++) DownloadPlaybackRig.libraryFile(id, i),
      ]);
      expect(rig.results.single.switched, isTrue);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, const Duration(minutes: 3, seconds: 1));
      expect(rig.state.downloading, isFalse);
      expect(rig.mem.filesUnder('/downloads'), isEmpty);
      expect(
        (await rig.downloads.entryOf(_book)).state,
        DownloadEntryState.finished,
      );
    });

    test('at a boundary: the wait resumes from the library copy', () async {
      final id = await threeFiles();
      await rig.completeFile(_book, 0);
      await rig.completeFile(_book, 1);
      await playNearEndOf(id, 1);
      await rig.advance(_s(2));
      expect(rig.state.status, PlaybackStatus.waiting);
      await rig.completeFile(_book, 2);
      await rig.advance(_s(1));
      expect(rig.results.single.switched, isTrue);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, rigFileLength * 2 + _s(1));
      expect(
        rig.backend.sources[2].location,
        DownloadPlaybackRig.libraryFile(id, 2),
      );
    });

    test('a refused switch pauses with the message', () async {
      final wrong = FakeBookSource();
      rig = DownloadPlaybackRig(switchTo: () => wrong);
      final id = await rig.enqueue(_book);
      wrong.add(_libraryBook(id, _book, files: 2));
      await rig.completeFile(_book, 0);
      await rig.engine.load(id);
      await rig.engine.play();
      await rig.advance(_s(30));
      await rig.completeFile(_book, 1);
      await rig.completeFile(_book, 2);
      final result = rig.results.single;
      expect(result.switched, isFalse);
      expect(result.message, DownloadPlaybackStrings.switchFailed);
      expect(rig.state.isPlaying, isFalse);
      expect(rig.state.status, PlaybackStatus.paused);
    });

    test('a book that is not loaded is left alone', () async {
      final id = await threeFiles();
      for (var i = 0; i < 3; i++) {
        await rig.completeFile(_book, i);
      }
      expect(rig.results, isEmpty);
      expect(rig.library.watchers(id), 0);
      expect(await rig.source.open(id), isNotNull);
    });

    test(
      'without the commit hook the player is left on deleted files',
      () async {
        // Why the hook exists: a switch made when the manager reports
        // `finished` comes too late, the library deleted the staged files
        // before it confirmed.
        rig = DownloadPlaybackRig(commitHook: false);
        final id = await rig.enqueue(_book);
        await rig.completeFile(_book, 0);
        await rig.engine.load(id);
        await rig.engine.play();
        await rig.completeFile(_book, 1);
        await rig.completeFile(_book, 2);
        expect(
          (await rig.downloads.entryOf(_book)).state,
          DownloadEntryState.finished,
        );
        final locations = rig.backend.sources.map((s) => s.location).toList();
        expect(locations, everyElement(startsWith('/downloads/')));
        expect(locations.map(rig.mem.lengthOf), everyElement(isNull));
      },
    );
  });

  group('real files in a temp dir', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('golpo_315_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('the player never points at a deleted staged file', () async {
      final clock = FakeClock();
      final stagedDir = Directory('${tmp.path}/staged')..createSync();
      final libDir = Directory('${tmp.path}/library')..createSync();
      const id = 'book-1';
      final staged = [
        for (var i = 0; i < 3; i++)
          (File('${stagedDir.path}/$i')..writeAsBytesSync([i])).path,
      ];
      PlayableBook at(List<String> paths) => PlayableBook(
        id: id,
        title: 'T',
        files: [
          for (var i = 0; i < paths.length; i++)
            PlayableFile(index: i, location: paths[i], duration: rigFileLength),
        ],
      );
      final stagingSource = FakeBookSource()..add(at(staged));
      final librarySource = FakeBookSource();
      final backend = FakeAudioBackend(clock, defaultDuration: rigFileLength);
      final engine = PlaybackEngine(
        backend: backend,
        // Every staged file is complete here, so the store must know the
        // book (the engine refuses a complete book it does not know).
        store: FakePlaybackStore(clock, {
          id: (rigFileLength * 3).inMilliseconds,
        }, deferPositions: true),
        source: stagingSource,
        clock: clock,
      );
      final handover = DownloadPlaybackHandover(
        engine: engine,
        librarySource: () => librarySource,
        clock: clock,
      );
      final violations = <String>[];
      void check(String when) {
        for (final s in backend.sources) {
          if (!File(s.location).existsSync()) {
            violations.add('$when: ${s.location}');
          }
        }
      }

      // A library stand-in that really moves the files: copy, commit, then
      // (after the hook) delete the staged copies, checking each time.
      Future<CompletedDownloadResult> importer(CompletedDownload d) async {
        final copies = [
          for (var i = 0; i < d.files.length; i++)
            File(d.files[i]).copySync('${libDir.path}/${i + 1}.mp3').path,
        ];
        librarySource.add(at(copies));
        check('after commit');
        await d.onCommitted?.call();
        for (final f in d.files) {
          check('before deleting $f');
          File(f).deleteSync();
          check('after deleting $f');
        }
        return CompletedDownloadAdded(
          book: LibraryBook(
            id: d.bookId,
            parentId: null,
            sortOrder: 0,
            title: 'T',
            addedAt: DateTime.utc(2026),
          ),
        );
      }

      final handler = AudiobookHandoffHandler(
        addCompletedDownload: importer,
        delay: (_) async {},
        onLibraryCommitted: handover.libraryCommitted,
      );
      await engine.load(id);
      await engine.play();
      clock.advance(const Duration(minutes: 2));
      await pumpEventQueue();
      await handler.handOff(
        HandoffRequest(
          entry: DownloadEntry(
            id: 'e1',
            kind: DownloadKind.audiobook,
            bookId: id,
            pluginId: 'p',
            itemId: 'i',
            title: 'T',
            state: DownloadEntryState.active,
            queueOrder: 1,
            cellularOnce: false,
            enqueuedAt: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
          files: [
            for (var i = 0; i < 3; i++)
              HandoffFile(ordinal: i, path: staged[i], mimeType: 'audio/mpeg'),
          ],
        ),
      );
      clock.advance(_s(1));
      await pumpEventQueue();
      expect(violations, isEmpty);
      expect(staged.map((p) => File(p).existsSync()), everyElement(isFalse));
      expect(
        backend.sources.map((s) => s.location),
        everyElement(startsWith(libDir.path)),
      );
      expect(
        engine.state.status,
        PlaybackStatus.playing,
        reason: '${engine.state}',
      );
      expect(engine.state.position, const Duration(minutes: 2, seconds: 1));
      await engine.dispose();
      await handover.dispose();
    });
  });
}
