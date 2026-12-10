@Tags(['playback-engine'])
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _m(int m) => Duration(minutes: m);

const _a = 'a'; // saved at 10:00
const _b = 'b'; // saved at 20:00
const _gone = 'gone'; // its only file is missing
const _part = 'part'; // the second of its two files is missing

PlayableBook _book(String id, {int files = 1}) => PlayableBook(
  id: id,
  title: 'Book $id',
  files: [
    for (var i = 0; i < files; i++)
      PlayableFile(
        index: i,
        location: '/books/$id/${i + 1}.mp3',
        duration: _m(60),
      ),
  ],
);

/// A book source whose `open` can be held, to order overlapping requests.
final class _HeldSource implements BookSource {
  _HeldSource(this.inner);

  final FakeBookSource inner;
  final Map<String, Completer<void>> holds = {};

  /// Books that are deleted right after their next successful open.
  final Set<String> deleteAfterOpen = {};
  final Set<String> _deleted = {};

  @override
  Future<PlayableBook> open(String bookId) async {
    final hold = holds.remove(bookId);
    if (hold != null) await hold.future;
    if (_deleted.contains(bookId)) {
      throw BookSourceException(BookSourceFailure.unknownBook, bookId);
    }
    final book = await inner.open(bookId);
    if (deleteAfterOpen.remove(bookId)) _deleted.add(bookId);
    return book;
  }

  @override
  Stream<Set<int>> watchAvailableFiles(String bookId) =>
      inner.watchAvailableFiles(bookId);

  @override
  Future<String?> nextBookId(String bookId) => inner.nextBookId(bookId);
}

final class _Rig {
  _Rig() {
    fake
      ..add(_book(_a))
      ..add(_book(_b))
      ..add(_book(_gone))
      ..markMissing(_gone, {0})
      ..add(_book(_part, files: 2))
      ..markMissing(_part, {1});
    backend = FakeAudioBackend(clock, defaultDuration: _m(60));
    store = FakePlaybackStore(clock, {
      _a: _m(60).inMilliseconds,
      _b: _m(60).inMilliseconds,
      _gone: _m(60).inMilliseconds,
      _part: _m(120).inMilliseconds,
    });
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
    );
    launcher = PlaybackBookLauncher(
      engine: engine,
      source: source,
      beforePlay: () async {
        prepared.add(engine.state.bookId);
        await beforePlayGate?.future;
      },
    );
  }

  final clock = FakeClock();
  final fake = FakeBookSource();
  late final source = _HeldSource(fake);
  late final FakeAudioBackend backend;
  late final FakePlaybackStore store;
  late final PlaybackEngine engine;
  late final PlaybackBookLauncher launcher;

  /// The engine's book each time the platform hook ran.
  final List<String?> prepared = [];
  Completer<void>? beforePlayGate;

  PlaybackState get state => engine.state;

  Future<void> seed() async {
    await store.savePosition(_a, _m(10).inMilliseconds);
    await store.savePosition(_b, _m(20).inMilliseconds);
  }

  List<String> get loadedFiles => [
    for (final c in backend.callsNamed('load'))
      (c.args.first! as List<BackendSource>).first.location,
  ];
}

void main() {
  late _Rig rig;

  setUp(() async {
    rig = _Rig();
    await rig.seed();
  });

  test('open loads at the saved position, runs the hook, then plays', () async {
    final result = await rig.launcher.open(_a);
    await pumpEventQueue();

    expect(result, BookLaunchResult.opened);
    expect(rig.state.bookId, _a);
    expect(rig.state.status, PlaybackStatus.playing);
    expect(rig.state.position, _m(10));
    expect(rig.prepared, [_a], reason: 'hook after load, before play');
    expect(rig.backend.callsNamed('play'), hasLength(1));
  });

  test('open of the loaded book plays without reloading', () async {
    await rig.launcher.open(_a);
    await rig.engine.seek(_m(15));
    await rig.engine.pause();

    final result = await rig.launcher.open(_a);
    await pumpEventQueue();

    expect(result, BookLaunchResult.opened);
    expect(rig.backend.callsNamed('load'), hasLength(1));
    expect(rig.state.status, PlaybackStatus.playing);
    expect(rig.state.position, _m(15));
    expect(rig.prepared, [_a, _a]);
  });

  test('resume plays the loaded book, or opens another', () async {
    await rig.launcher.open(_a);
    await rig.engine.pause();

    expect(await rig.launcher.resume(_a), BookLaunchResult.opened);
    await pumpEventQueue();
    expect(rig.state.status, PlaybackStatus.playing);
    expect(rig.backend.callsNamed('load'), hasLength(1));

    expect(await rig.launcher.resume(_b), BookLaunchResult.opened);
    await pumpEventQueue();
    expect(rig.state.bookId, _b);
    expect(rig.state.position, _m(20));
    expect(rig.state.status, PlaybackStatus.playing);
  });

  test('an unknown book is not found and the playing book goes on', () async {
    await rig.launcher.open(_a);

    expect(await rig.launcher.open('nope'), BookLaunchResult.notFound);
    expect(rig.state.bookId, _a);
    expect(rig.state.status, PlaybackStatus.playing);
  });

  test(
    'a book with missing files is refused without touching the engine',
    () async {
      await rig.launcher.open(_a);
      final calls = rig.backend.calls.length;

      expect(await rig.launcher.open(_gone), BookLaunchResult.missingFiles);
      expect(rig.state.bookId, _a);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.backend.calls.length, calls);
    },
  );

  test('a partly missing book opens with the missing file shown', () async {
    expect(await rig.launcher.open(_part), BookLaunchResult.opened);
    expect(rig.state.bookId, _part);
    expect(rig.state.status, PlaybackStatus.error);
    expect(rig.state.error!.kind, PlaybackErrorKind.missingFiles);
    expect(rig.state.error!.canRetry, isTrue);
  });

  test('a book deleted during the load leaves no half-opened book', () async {
    await rig.launcher.open(_a);
    // The launcher's own check passes; the engine's open then finds no book.
    rig.source.deleteAfterOpen.add(_b);

    expect(await rig.launcher.open(_b), BookLaunchResult.notFound);
    expect(rig.state, PlaybackState.initial);
  });

  test('a book in an error state is opened again', () async {
    await rig.launcher.open(_a);
    rig.backend.injectError(
      const BackendError(BackendErrorKind.decode, fileIndex: 0),
    );
    await pumpEventQueue();
    expect(rig.state.status, PlaybackStatus.error);

    expect(await rig.launcher.open(_a), BookLaunchResult.opened);
    await pumpEventQueue();
    expect(rig.state.status, PlaybackStatus.playing);
    expect(rig.backend.callsNamed('load'), hasLength(2));
  });

  test('a double tap loads once and plays the book', () async {
    final first = rig.launcher.open(_a);
    final second = rig.launcher.open(_a);
    final results = await Future.wait([first, second]);
    await pumpEventQueue();

    expect(results, everyElement(BookLaunchResult.opened));
    expect(rig.backend.callsNamed('load'), hasLength(1));
    expect(rig.state.bookId, _a);
    expect(rig.state.status, PlaybackStatus.playing);
  });

  test(
    'a second tap while the first book loads: the second book plays',
    () async {
      final held = Completer<void>();
      var holding = true;
      rig.backend.gate = (call) {
        if (call.name != 'load' || !holding) return Future.value();
        holding = false;
        return held.future;
      };
      final first = rig.launcher.open(_a);
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.loading);
      expect(rig.state.bookId, _a);
      final second = rig.launcher.open(_b);
      await pumpEventQueue();
      held.complete();
      await Future.wait([first, second]);
      await pumpEventQueue();

      expect(rig.state.bookId, _b);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(20));
      expect(rig.loadedFiles.last, '/books/$_b/1.mp3');
    },
  );

  test(
    'a second tap while the first is checked: only the second loads',
    () async {
      final hold = rig.source.holds[_a] = Completer<void>();
      final first = rig.launcher.open(_a);
      final second = rig.launcher.open(_b);
      await second;
      hold.complete();
      await first;
      await pumpEventQueue();

      expect(rig.loadedFiles, ['/books/$_b/1.mp3']);
      expect(rig.state.bookId, _b);
      expect(rig.state.status, PlaybackStatus.playing);
    },
  );

  test('switching while the hook of the first book runs', () async {
    final gate = rig.beforePlayGate = Completer<void>();
    final first = rig.launcher.open(_a);
    await pumpEventQueue();
    expect(rig.prepared, [_a]);
    rig.beforePlayGate = null;
    await rig.launcher.open(_b);
    gate.complete();
    await first;
    await pumpEventQueue();

    expect(rig.state.bookId, _b);
    expect(rig.state.status, PlaybackStatus.playing);
  });

  test('unload stops the loaded book and leaves no book', () async {
    await rig.launcher.open(_a);
    await rig.launcher.unload(_a);

    expect(rig.state, PlaybackState.initial);
    expect(rig.backend.status, BackendStatus.idle);
  });

  test('unload of another book changes nothing', () async {
    await rig.launcher.open(_a);
    await rig.launcher.unload(_b);

    expect(rig.state.bookId, _a);
    expect(rig.state.status, PlaybackStatus.playing);
  });

  test('unload during an open cancels it', () async {
    final hold = rig.source.holds[_a] = Completer<void>();
    final open = rig.launcher.open(_a);
    await pumpEventQueue();
    await rig.launcher.unload(_a);
    hold.complete();
    await open;
    await pumpEventQueue();

    expect(rig.state, PlaybackState.initial);
    expect(rig.backend.callsNamed('play'), isEmpty);
  });

  test('unload of another book does not cancel an open', () async {
    final hold = rig.source.holds[_a] = Completer<void>();
    final open = rig.launcher.open(_a);
    await pumpEventQueue();
    await rig.launcher.unload(_b);
    hold.complete();
    await open;
    await pumpEventQueue();

    expect(rig.state.bookId, _a);
    expect(rig.state.status, PlaybackStatus.playing);
  });
}
