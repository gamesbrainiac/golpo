@Tags(['playback-engine'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);

const _id = 'dl';

/// Three files of 10:00 under [root]; chapters per file.
PlayableBook _book({
  String root = '/staging',
  List<Duration>? durations,
  String id = _id,
}) {
  final d = durations ?? [_m(10), _m(10), _m(10)];
  return PlayableBook(
    id: id,
    title: 'Downloading',
    files: [
      for (var i = 0; i < d.length; i++)
        PlayableFile(
          index: i,
          location: '$root/$id/${i + 1}.mp3',
          duration: d[i],
        ),
    ],
  );
}

/// A backend that offers only the base [AudioBackend] calls (no
/// [UpdatableAudioBackend]), delegating to a fake.
final class _PlainBackend implements AudioBackend {
  _PlainBackend(this.inner);

  final FakeAudioBackend inner;

  @override
  BackendStatus get status => inner.status;
  @override
  Stream<BackendStatus> get statuses => inner.statuses;
  @override
  Duration get position => inner.position;
  @override
  Stream<Duration> get positions => inner.positions;
  @override
  int get currentIndex => inner.currentIndex;
  @override
  Stream<int> get currentIndexes => inner.currentIndexes;
  @override
  Stream<FileDuration> get durations => inner.durations;
  @override
  Stream<BackendError> get errors => inner.errors;
  @override
  double get maxVolume => inner.maxVolume;
  @override
  Future<void> load(
    List<BackendSource> sources, {
    int index = 0,
    Duration position = Duration.zero,
  }) => inner.load(sources, index: index, position: position);
  @override
  Future<void> play() => inner.play();
  @override
  Future<void> pause() => inner.pause();
  @override
  Future<void> seek(int index, Duration position) =>
      inner.seek(index, position);
  @override
  Future<void> setSpeed(double speed) => inner.setSpeed(speed);
  @override
  Future<void> setVolume(double volume) => inner.setVolume(volume);
  @override
  Future<void> stop() => inner.stop();
  @override
  Future<void> dispose() => inner.dispose();
}

final class _Rig {
  _Rig({
    Set<int> available = const {0},
    bool plain = false,
    bool storeKnowsBook = true,
    PlayableBook? book,
  }) {
    final b = book ?? _book();
    staging.add(b, available: available);
    library.add(
      _book(root: '/library', durations: [for (final f in b.files) f.duration]),
    );
    fake = FakeAudioBackend(clock);
    backend = plain ? _PlainBackend(fake) : fake;
    store = FakePlaybackStore(clock, {
      if (storeKnowsBook) _id: _m(30).inMilliseconds,
    }, deferPositions: true);
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: staging,
      clock: clock,
      settings: InMemoryPlaybackSettingsStore(),
    );
    engine.states.listen(states.add);
  }

  final clock = FakeClock();
  final staging = FakeBookSource();
  final library = FakeBookSource();
  late final FakeAudioBackend fake;
  late final AudioBackend backend;
  late final FakePlaybackStore store;
  late final PlaybackEngine engine;
  final List<PlaybackState> states = [];

  PlaybackState get state => engine.state;

  Future<void> advance(Duration d) async {
    clock.advance(d);
    await pumpEventQueue();
  }

  Future<void> complete(Set<int> files) async {
    staging.setAvailable(_id, files);
    await pumpEventQueue();
  }

  /// Loads, seeks to 0:02 before the end of file [index] and plays.
  Future<void> playNearEndOf(int index) async {
    await engine.load(_id);
    final t = state.timeline!;
    await engine.seek(t.fileStart(index) + t.fileDuration(index) - _s(2));
    await engine.play();
    await pumpEventQueue();
  }

  /// Plays into the boundary after file [index] (the last complete one).
  Future<void> waitAtEndOf(int index) async {
    await playNearEndOf(index);
    await advance(_s(2));
    expect(state.status, PlaybackStatus.waiting, reason: '$state');
  }
}

void main() {
  group('opening a downloading book', () {
    test('loads only the complete files and reports the download', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      final s = rig.state;
      expect(s.status, PlaybackStatus.ready);
      expect(s.downloading, isTrue);
      expect(s.canPlay, isTrue);
      expect(s.availability!.playableFiles, 1);
      expect(rig.fake.sources.map((x) => x.location), ['/staging/dl/1.mp3']);
      // Duration and chapters come from the book's metadata.
      expect(s.total, _m(30));
      expect(s.totalIsPartial, isFalse);
      expect(s.chapterCount, 3);
      expect(s.remainingInBook, _m(30));
    });

    test('plays the first file', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      await rig.engine.play();
      await rig.advance(_s(5));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _s(5));
    });

    test('with no complete file play is unavailable', () async {
      final rig = _Rig(available: {});
      await rig.engine.load(_id);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.canPlay, isFalse);
      expect(rig.state.downloading, isTrue);
      expect(rig.fake.callsNamed('load'), isEmpty);
      await rig.engine.play();
      await rig.advance(_s(5));
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.fake.callsNamed('play'), isEmpty);
    });

    test('the first file completing makes play available', () async {
      final rig = _Rig(available: {});
      await rig.engine.load(_id);
      await rig.complete({0});
      expect(rig.state.canPlay, isTrue);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.fake.sources, hasLength(1));
      await rig.engine.play();
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('unknown durations of missing files mark the total partial', () async {
      final rig = _Rig(
        book: _book(durations: [_m(10), Duration.zero, Duration.zero]),
      );
      await rig.engine.load(_id);
      expect(rig.state.total, _m(10));
      expect(rig.state.totalIsPartial, isTrue);
    });

    test('a fully local book is not downloading', () async {
      final rig = _Rig(available: {0, 1, 2});
      await rig.engine.load(_id);
      expect(rig.state.downloading, isFalse);
      expect(rig.state.totalIsPartial, isFalse);
      expect(rig.fake.sources, hasLength(3));
    });
  });

  group('waiting at a boundary', () {
    test(
      'the end of the last complete file waits, holding the position',
      () async {
        final rig = _Rig();
        await rig.waitAtEndOf(0);
        final s = rig.state;
        expect(s.position, _m(10));
        expect(s.fileIndex, 1);
        expect(s.isPlaying, isTrue);
        expect(s.stalled, isFalse);
        expect(rig.fake.status.isSounding, isFalse);
        await rig.advance(_s(10));
        expect(rig.state.status, PlaybackStatus.waiting);
        expect(rig.state.position, _m(10));
      },
    );

    test('waiting never reports the book finished', () async {
      final rig = _Rig(
        book: _book(durations: [_m(10), Duration.zero, Duration.zero]),
      );
      await rig.waitAtEndOf(0);
      // The known audio ends here, yet the book is not over.
      expect(rig.state.position, rig.state.total);
      expect(
        rig.states.map((s) => s.status),
        isNot(contains(PlaybackStatus.completed)),
      );
      expect((await rig.store.load(_id))!.finished, isFalse);
    });

    test('resumes by itself when the file completes', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.complete({0, 1});
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.fake.currentIndex, 1);
      await rig.advance(_s(1));
      expect(rig.state.position, _m(10) + _s(1));
      expect(rig.state.availability!.playableFiles, 2);
    });

    test('the automatic resume does not smart-rewind', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.advance(_m(10));
      await rig.complete({0, 1});
      expect(rig.state.position, _m(10));
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('a later file completing keeps waiting', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.complete({0, 2});
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.fake.sources, hasLength(1));
    });

    test(
      'completion while the last complete file plays continues without a gap',
      () async {
        final rig = _Rig();
        await rig.playNearEndOf(0);
        await rig.complete({0, 1});
        final loads = rig.fake.callsNamed('load').length;
        await rig.advance(_s(3));
        expect(rig.state.status, PlaybackStatus.playing);
        expect(rig.state.position, _m(10) + _s(1));
        expect(rig.fake.currentIndex, 1);
        expect(rig.fake.callsNamed('load'), hasLength(loads));
        expect(
          rig.states.map((s) => s.status),
          isNot(contains(PlaybackStatus.waiting)),
        );
      },
    );

    test('the position is saved when waiting starts', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      expect(rig.store.durablePositions[_id], _m(10).inMilliseconds);
    });

    test('pause while waiting cancels the intent', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.engine.pause();
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.isPlaying, isFalse);
      expect(rig.state.position, _m(10));
      await rig.complete({0, 1});
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.fake.status.playing, isFalse);
      expect(rig.state.position, _m(10));
    });

    test(
      'play after a pause while waiting rewinds into the downloaded audio',
      () async {
        final rig = _Rig();
        await rig.waitAtEndOf(0);
        await rig.engine.pause();
        await rig.advance(_m(10));
        await rig.engine.play();
        await pumpEventQueue();
        expect(rig.state.status, PlaybackStatus.playing);
        expect(rig.state.position, lessThan(_m(10)));
      },
    );

    test('play while held and still missing waits again', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.engine.pause();
      await rig.engine.setSmartRewind(
        rig.engine.smartRewind.withEnabled(false),
      );
      await rig.engine.play();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.waiting);
    });
  });

  group('moving into audio not downloaded yet', () {
    test('a seek into a missing file waits there while playing', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      await rig.engine.play();
      await rig.advance(_s(1));
      await rig.engine.seek(_m(25));
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.state.position, _m(25));
      expect(rig.fake.status.playing, isFalse);
      await rig.complete({0, 1});
      expect(rig.state.status, PlaybackStatus.waiting);
      await rig.complete({0, 1, 2});
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.fake.currentIndex, 2);
      expect(rig.fake.position, _m(5));
    });

    test('a seek into a missing file while paused holds it paused', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      await rig.engine.seek(_m(15));
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.position, _m(15));
      await rig.complete({0, 1});
      expect(rig.state.status, PlaybackStatus.ready);
      await rig.engine.play();
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(15) + _s(1));
    });

    test('a seek beyond the known total is clamped and waits', () async {
      final rig = _Rig(
        book: _book(durations: [_m(10), Duration.zero, Duration.zero]),
      );
      await rig.engine.load(_id);
      await rig.engine.play();
      await rig.engine.seek(_m(50));
      await pumpEventQueue();
      expect(rig.state.position, _m(10));
      expect(rig.state.status, PlaybackStatus.waiting);
    });

    test('a seek back out of waiting plays the downloaded audio', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.engine.seek(_m(5));
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(5) + _s(1));
    });

    test('a chapter jump and a skip into missing audio wait', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      await rig.engine.play();
      await rig.engine.nextChapter();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.state.position, _m(10));
      await rig.engine.skipForward();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.state.position, _m(10) + _s(30));
      await rig.engine.previousChapter();
      await pumpEventQueue();
      // Back in chapter 2 at its start (more than 3 s in): still missing.
      expect(rig.state.position, _m(10));
      await rig.engine.seekToChapter(0);
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _s(1));
    });

    test('a saved position in a missing file loads held', () async {
      final rig = _Rig();
      await rig.store.savePosition(_id, _m(12).inMilliseconds);
      await rig.store.flush();
      await rig.engine.load(_id);
      expect(rig.state.position, _m(12));
      expect(rig.state.status, PlaybackStatus.ready);
      await rig.engine.setSmartRewind(
        rig.engine.smartRewind.withEnabled(false),
      );
      await rig.engine.play();
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.waiting);
    });
  });

  group('stalled downloads', () {
    test('30 s without progress while waiting is stalled', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.advance(PlaybackLimits.waitingStallTimeout - _s(1));
      expect(rig.state.stalled, isFalse);
      expect(rig.state.waitingActions, isEmpty);
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.waiting);
      expect(rig.state.stalled, isTrue);
      expect(rig.state.waitingActions, [
        WaitingAction.keepWaiting,
        WaitingAction.stop,
      ]);
    });

    test('progress restarts the stall clock', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.advance(_s(20));
      rig.staging.reportProgress(_id);
      await pumpEventQueue();
      await rig.advance(_s(20));
      expect(rig.state.stalled, isFalse);
      await rig.advance(_s(10));
      expect(rig.state.stalled, isTrue);
      rig.staging.reportProgress(_id);
      await pumpEventQueue();
      expect(rig.state.stalled, isFalse);
    });

    test('keep waiting clears the stall and waits again', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      await rig.advance(PlaybackLimits.waitingStallTimeout);
      await rig.engine.keepWaiting();
      expect(rig.state.stalled, isFalse);
      expect(rig.state.status, PlaybackStatus.waiting);
      await rig.advance(PlaybackLimits.waitingStallTimeout);
      expect(rig.state.stalled, isTrue);
      // Stop is a pause.
      await rig.engine.pause();
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.state.stalled, isFalse);
    });

    test('no stall clock runs while paused or playing', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      await rig.engine.seek(_m(15));
      await rig.advance(_m(2));
      expect(rig.state.stalled, isFalse);
    });
  });

  group('source failures', () {
    test('a failure while waiting is the missing-files error', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      rig.staging.failDownload(
        _id,
        const BookSourceException(
          BookSourceFailure.missingFiles,
          _id,
          missingIndexes: [1, 2],
          missingNames: ['2.mp3', '3.mp3'],
          fileCount: 3,
        ),
      );
      await pumpEventQueue();
      final s = rig.state;
      expect(s.status, PlaybackStatus.error);
      expect(s.error!.kind, PlaybackErrorKind.missingFiles);
      expect(s.error!.fileIndex, 1);
      expect(s.error!.fileName, '2.mp3');
      expect(s.error!.position, _m(10));
      expect(s.error!.canRetry, isTrue);
      await rig.advance(_m(1));
      expect(rig.state.status, PlaybackStatus.error);
    });

    test('a failure while playing errors at the boundary', () async {
      final rig = _Rig();
      await rig.playNearEndOf(0);
      rig.staging.failDownload(
        _id,
        const BookSourceException(BookSourceFailure.missingFiles, _id),
      );
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.playing);
      await rig.advance(_s(3));
      expect(rig.state.status, PlaybackStatus.error);
      expect(rig.state.error!.position, _m(10));
    });

    test('a file that vanished with a cancelled download is the cancel, '
        'with nothing to retry or skip', () async {
      final rig = _Rig(available: {0, 1});
      await rig.playNearEndOf(0);
      rig.staging.failDownload(
        _id,
        const BookSourceException(
          BookSourceFailure.unknownBook,
          _id,
          downloadStop: DownloadStop.cancelled,
        ),
      );
      await pumpEventQueue();
      // The cancel deleted the staged files; the player enters the next one.
      rig.fake.missingLocations.add('/staging/$_id/2.mp3');
      await rig.advance(_s(3));
      final error = rig.state.error!;
      expect(rig.state.status, PlaybackStatus.error);
      expect(error.downloadStop, DownloadStop.cancelled);
      expect(error.canRetry, isFalse);
      expect(error.canSkip, isFalse);
    });

    test('retry watches the source again', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      rig.staging.failDownload(
        _id,
        const BookSourceException(BookSourceFailure.missingFiles, _id),
      );
      await pumpEventQueue();
      rig.staging
        ..clearFailure(_id)
        ..setAvailable(_id, {0, 1});
      await rig.engine.retry();
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(10) + _s(1));
    });

    test('an unknown book from the source is not retryable', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      rig.staging.failDownload(
        _id,
        const BookSourceException(BookSourceFailure.unknownBook, _id),
      );
      await pumpEventQueue();
      expect(rig.state.error!.kind, PlaybackErrorKind.unknownBook);
      expect(rig.state.error!.canRetry, isFalse);
    });
  });

  group('sleep timer while waiting', () {
    test('keeps counting and its pause wins', () async {
      final rig = _Rig();
      final timer = SleepTimer(
        engine: rig.engine,
        clock: rig.clock,
        fadeOut: false,
      );
      addTearDown(timer.dispose);
      await rig.waitAtEndOf(0);
      timer.startPreset(5);
      await rig.advance(_m(5));
      await pumpEventQueue();
      expect(rig.state.status, PlaybackStatus.paused);
      await rig.complete({0, 1});
      expect(rig.state.status, PlaybackStatus.paused);
      expect(rig.fake.status.playing, isFalse);
    });
  });

  group('replaceSource', () {
    test('mid-file switches locations without a restart', () async {
      final rig = _Rig(available: {0, 1, 2});
      await rig.engine.load(_id);
      await rig.engine.play();
      await rig.advance(_m(1));
      final loads = rig.fake.callsNamed('load').length;
      expect(await rig.engine.replaceSource(rig.library), isTrue);
      await pumpEventQueue();
      expect(rig.fake.callsNamed('load'), hasLength(loads));
      expect(rig.fake.callsNamed('seek'), hasLength(0));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(1));
      expect(rig.state.book!.files.first.location, '/library/dl/1.mp3');
      expect(rig.fake.sources.map((s) => s.location), [
        '/library/dl/1.mp3',
        '/library/dl/2.mp3',
        '/library/dl/3.mp3',
      ]);
      await rig.advance(_s(1));
      expect(rig.state.position, _m(1) + _s(1));
    });

    test('at a boundary resumes from the new location', () async {
      final rig = _Rig();
      await rig.waitAtEndOf(0);
      expect(await rig.engine.replaceSource(rig.library), isTrue);
      await rig.advance(_s(1));
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(10) + _s(1));
      expect(rig.fake.sources[1].location, '/library/dl/2.mp3');
      expect(rig.state.downloading, isFalse);
    });

    test('keeps a paused state paused', () async {
      final rig = _Rig(available: {0, 1, 2});
      await rig.engine.load(_id);
      await rig.engine.seek(_m(4));
      expect(await rig.engine.replaceSource(rig.library), isTrue);
      expect(rig.state.status, PlaybackStatus.ready);
      expect(rig.state.position, _m(4));
      expect(rig.fake.status.playing, isFalse);
    });

    test('later calls use the new source', () async {
      final rig = _Rig(available: {0, 1, 2});
      await rig.engine.load(_id);
      expect(await rig.engine.replaceSource(rig.library), isTrue);
      expect(rig.staging.watchers(_id), 0);
      expect(rig.library.watchers(_id), 1);
    });

    test('refuses a source whose files differ', () async {
      final rig = _Rig(available: {0, 1, 2});
      final other = FakeBookSource()
        ..add(_book(root: '/other', durations: [_m(10), _m(10)]));
      await rig.engine.load(_id);
      await rig.engine.play();
      expect(await rig.engine.replaceSource(other), isFalse);
      expect(rig.state.book!.files.first.location, '/staging/dl/1.mp3');
      expect(rig.staging.watchers(_id), 1);
      expect(other.watchers(_id), 0);
      final longer = FakeBookSource()
        ..add(_book(root: '/other', durations: [_m(10), _m(12), _m(10)]));
      expect(await rig.engine.replaceSource(longer), isFalse);
      final missing = FakeBookSource();
      expect(await rig.engine.replaceSource(missing), isFalse);
      expect(rig.state.status, PlaybackStatus.playing);
    });

    test('without a book just replaces the source', () async {
      final rig = _Rig();
      expect(await rig.engine.replaceSource(rig.library), isTrue);
      await rig.engine.load(_id);
      expect(rig.state.book!.files.first.location, '/library/dl/1.mp3');
    });

    test('a backend without updates reloads at the same position', () async {
      final rig = _Rig(available: {0, 1, 2}, plain: true);
      await rig.engine.load(_id);
      await rig.engine.play();
      await rig.advance(_m(1));
      expect(await rig.engine.replaceSource(rig.library), isTrue);
      final load = rig.fake.callsNamed('load').last;
      expect(
        (load.args[0]! as List).first,
        const BackendSource('/library/dl/1.mp3'),
      );
      expect(load.args.skip(1), [0, _m(1)]);
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.state.position, _m(1));
    });
  });

  group('a backend without updates', () {
    test('grows the list at the boundary', () async {
      final rig = _Rig(plain: true);
      await rig.playNearEndOf(0);
      await rig.complete({0, 1});
      await rig.advance(_s(3));
      // The reload at the boundary costs the second after it: a short gap.
      expect(rig.state.status, PlaybackStatus.playing);
      expect(rig.fake.sources, hasLength(2));
      expect(rig.state.position, _m(10));
      await rig.advance(_s(1));
      expect(rig.state.position, _m(10) + _s(1));
    });

    test('grows the list while paused', () async {
      final rig = _Rig(plain: true);
      await rig.engine.load(_id);
      await rig.complete({0, 1});
      expect(rig.fake.sources, hasLength(2));
    });
  });

  group('lifetime', () {
    test(
      'dispose while waiting cancels the watch and the stall clock',
      () async {
        final rig = _Rig();
        await rig.waitAtEndOf(0);
        expect(rig.staging.watchers(_id), 1);
        await rig.engine.dispose();
        expect(rig.staging.watchers(_id), 0);
        final calls = rig.fake.calls.length;
        rig.staging.setAvailable(_id, {0, 1});
        await rig.advance(_m(1));
        expect(rig.fake.calls, hasLength(calls));
      },
    );

    test('loading another book stops watching the first', () async {
      final rig = _Rig();
      rig.staging.add(_book(id: 'other'));
      await rig.engine.load(_id);
      await rig.engine.load('other');
      expect(rig.staging.watchers(_id), 0);
    });

    test('unload stops watching', () async {
      final rig = _Rig();
      await rig.engine.load(_id);
      await rig.engine.unload(_id);
      expect(rig.staging.watchers(_id), 0);
    });
  });

  group('positions before the hand-off', () {
    test('a downloading book the store does not know still plays', () async {
      // The library store refuses positions of books it does not hold
      // (foreign key on Items); see the skipped test below.
      final rig = _Rig(storeKnowsBook: false);
      await rig.engine.load(_id);
      expect(rig.state.status, PlaybackStatus.ready);
      await rig.engine.play();
      await rig.advance(_s(10));
      await rig.engine.pause();
      expect(rig.state.position, _s(10));
      expect(rig.store.durablePositions, isEmpty);
    });

    test(
      'a position saved while downloading survives a restart',
      () async {
        final rig = _Rig(storeKnowsBook: false);
        await rig.engine.load(_id);
        await rig.engine.play();
        await rig.advance(_s(10));
        await rig.engine.pause();
        expect(rig.store.durablePositions[_id], _s(10).inMilliseconds);
      },
      skip:
          'GAP (owner decision): the design keys positions by the bookId '
          'assigned at enqueue but does not say where they live before the '
          'hand-off, and the library PlaybackStore refuses books not yet in '
          'Items. Positions made while downloading are lost until then.',
    );
  });
}
