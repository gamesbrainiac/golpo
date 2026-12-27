import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/contract_testing.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:just_audio/just_audio.dart';

import 'fake_player_port.dart';

const _a = '/books/x/a.mp3';
const _b = '/books/x/b.mp3';
const _c = '/books/x/c.mp3';
const _sources = [BackendSource(_a), BackendSource(_b), BackendSource(_c)];

Duration _s(int s) => Duration(seconds: s);

/// Lets the fake player's asynchronous events arrive.
Future<void> _settle() => pumpEventQueue();

void main() {
  late FakeClock clock;
  late FakePlayerPort player;
  late int sessionSetups;
  late Set<String> existing;

  JustAudioBackend make({bool boost = true, Set<String> broken = const {}}) {
    clock = FakeClock();
    sessionSetups = 0;
    existing = {_a, _b, _c};
    player = FakePlayerPort(
      clock,
      durations: {
        _a: _s(10),
        _b: _s(20),
        _c: _s(30),
        '/books/y/a.mp3': _s(10),
        '/books/y/b.mp3': _s(20),
      },
      broken: {...broken},
      supportsBoost: boost,
    );
    return JustAudioBackend(
      supportsBoost: boost,
      createPlayer: () => player,
      configureSession: () async => sessionSetups++,
      clock: clock,
      fileExists: existing.contains,
    );
  }

  audioBackendContract(
    'JustAudioBackend over a fake just_audio player',
    make,
    sources: const [BackendSource(_a), BackendSource(_b)],
    elapse: (d) async {
      await _settle();
      clock.advance(d);
      await _settle();
    },
  );

  updatableAudioBackendContract(
    'JustAudioBackend over a fake just_audio player',
    make,
    sources: const [BackendSource(_a), BackendSource(_b)],
    moved: const [
      BackendSource('/books/y/a.mp3'),
      BackendSource('/books/y/b.mp3'),
    ],
    elapse: (d) async {
      await _settle();
      clock.advance(d);
      await _settle();
    },
  );

  group('JustAudioBackend', () {
    late JustAudioBackend backend;
    late List<BackendStatus> statuses;
    late List<int> indexes;
    late List<FileDuration> durations;
    late List<BackendError> errors;
    late List<Duration> positions;
    late List<String> order;

    void start({bool boost = true, Set<String> broken = const {}}) {
      backend = make(boost: boost, broken: broken);
      statuses = [];
      indexes = [];
      durations = [];
      errors = [];
      positions = [];
      order = [];
      backend.statuses.listen((s) {
        statuses.add(s);
        order.add('status ${s.phase.name}');
      });
      backend.currentIndexes.listen(indexes.add);
      backend.durations.listen(durations.add);
      backend.errors.listen((e) {
        errors.add(e);
        order.add('error ${e.kind.name}');
      });
      backend.positions.listen(positions.add);
      addTearDown(backend.dispose);
    }

    test('updateSources appends the new files and swaps only the files that '
        'are not playing', () async {
      start();
      await backend.load(_sources, index: 1);
      player.calls.clear();
      await backend.updateSources(const [
        BackendSource('/lib/a.mp3'),
        BackendSource('/lib/b.mp3'),
        BackendSource(_c),
        BackendSource('/lib/d.mp3'),
      ]);
      expect(player.calls, [
        'replaceSourceAt(0, /lib/a.mp3)',
        'addSources([/lib/d.mp3])',
      ], reason: 'file 1 plays on from where it was opened; c is unchanged');
      expect(backend.currentIndex, 1);
    });

    test(
      'creates no player and no audio session before the first load',
      () async {
        var created = 0;
        var sessions = 0;
        final lazy = JustAudioBackend(
          createPlayer: () {
            created++;
            return FakePlayerPort(FakeClock());
          },
          configureSession: () async => sessions++,
          clock: FakeClock(),
        );
        await lazy.setSpeed(1.5);
        await lazy.setVolume(0.5);
        await lazy.pause();
        expect((created, sessions), (0, 0));
        await lazy.load(const [BackendSource(_a)]);
        await lazy.load(const [BackendSource(_b)]);
        expect((created, sessions), (1, 1), reason: 'once, at the first load');
        await lazy.dispose();
      },
    );

    test(
      'speed and volume set before load reach the player when it is made',
      () async {
        start();
        await backend.setSpeed(1.5);
        await backend.setVolume(0.5);
        await backend.load(_sources);
        expect(player.calls, containsAll(['setSpeed(1.5)', 'setVolume(0.5)']));
      },
    );

    test(
      'loads the files as one playlist at the saved file and offset',
      () async {
        start();
        await backend.load(_sources, index: 2, position: _s(7));
        expect(player.calls.first, 'setSources([$_a, $_b, $_c], 2, ${_s(7)})');
        expect(backend.status, const BackendStatus(BackendPhase.ready));
        expect(backend.position, _s(7));
        expect(indexes, [2]);
        expect(durations, [FileDuration(2, _s(30))]);
        expect(positions, [_s(7)]);
      },
    );

    group('state mapping', () {
      // processing state x playing -> expected status, after a load.
      final cases = <(ProcessingState, bool, BackendStatus)>[
        (
          ProcessingState.loading,
          false,
          const BackendStatus(BackendPhase.loading),
        ),
        (
          ProcessingState.loading,
          true,
          const BackendStatus(BackendPhase.loading, playing: true),
        ),
        (
          ProcessingState.buffering,
          false,
          const BackendStatus(BackendPhase.buffering),
        ),
        (
          ProcessingState.buffering,
          true,
          const BackendStatus(BackendPhase.buffering, playing: true),
        ),
        (ProcessingState.ready, false, const BackendStatus(BackendPhase.ready)),
        (
          ProcessingState.ready,
          true,
          const BackendStatus(BackendPhase.ready, playing: true),
        ),
        (
          ProcessingState.completed,
          false,
          const BackendStatus(BackendPhase.completed),
        ),
        (
          ProcessingState.completed,
          true,
          const BackendStatus(BackendPhase.completed),
        ),
      ];
      for (final (state, playing, expected) in cases) {
        test('${state.name}, playing $playing -> $expected', () async {
          start();
          await backend.load(_sources);
          player.emitState(state, playing: playing);
          await _settle();
          expect(backend.status, expected);
        });
      }

      test(
        'idle with an error code is failed; idle without one changes nothing',
        () async {
          start();
          await backend.load(_sources);
          player.emitState(ProcessingState.idle, playing: true);
          await _settle();
          expect(backend.status, const BackendStatus(BackendPhase.ready));
          player.emitState(ProcessingState.idle, playing: true, errorCode: 1);
          await _settle();
          expect(backend.status, const BackendStatus(BackendPhase.failed));
        },
      );

      test(
        'a pause made by the player itself (a call) shows as not playing',
        () async {
          start();
          await backend.load(_sources);
          await backend.play();
          player.emitState(ProcessingState.ready, playing: false);
          await _settle();
          expect(backend.status, const BackendStatus(BackendPhase.ready));
        },
      );

      test('completed only after the last file, then paused', () async {
        start();
        await backend.load(_sources, index: 2, position: _s(25));
        await backend.play();
        clock.advance(_s(4));
        await _settle();
        expect(backend.status.phase, BackendPhase.ready);
        clock.advance(_s(2));
        await _settle();
        expect(backend.status, const BackendStatus(BackendPhase.completed));
        expect(
          player.playing,
          isFalse,
          reason: 'play intent cleared at the end',
        );
        await backend.play();
        expect(backend.status.phase, BackendPhase.completed, reason: 'no-op');
      });

      test('hands over to the next file and reports its duration', () async {
        start();
        await backend.load(_sources, position: _s(9));
        indexes.clear();
        await backend.play();
        clock.advance(_s(2));
        await _settle();
        expect(indexes, [1]);
        expect(backend.currentIndex, 1);
        expect(durations.last, FileDuration(1, _s(20)));
        expect(backend.position, greaterThan(Duration.zero));
        expect(backend.status.isSounding, isTrue);
      });

      test('a corrected duration is reported again', () async {
        start();
        await backend.load(_sources);
        player.emitState(ProcessingState.ready, index: 0, duration: _s(11));
        await _settle();
        expect(durations, [FileDuration(0, _s(10)), FileDuration(0, _s(11))]);
      });

      test('buffering while playing, then sound again', () async {
        start();
        await backend.load(_sources);
        await backend.play();
        player.emitState(ProcessingState.buffering);
        await _settle();
        expect(
          backend.status,
          const BackendStatus(BackendPhase.buffering, playing: true),
        );
        player.emitState(ProcessingState.ready);
        await _settle();
        expect(backend.status.isSounding, isTrue);
      });
    });

    group("a hand-over whose first report carries the old file's clock", () {
      // What just_audio sends on iOS when a file ends by itself: the new
      // index with the position and time of the old file's last report, and a
      // corrected report a few milliseconds later.
      late DateTime oldReport;

      Future<void> playToTheEndOfTheFirstFile() async {
        start();
        await backend.load(_sources);
        await backend.play();
        await _settle();
        oldReport = player.playbackEvent.updateTime;
        clock.advance(const Duration(milliseconds: 9990));
        positions.clear();
        indexes.clear();
      }

      void handOver() => player.emit(
        PlaybackEvent(
          processingState: ProcessingState.ready,
          updateTime: oldReport,
          currentIndex: 1,
          // Long enough that the fake, which believes the clock, stays in it.
          duration: _s(60),
        ),
      );

      test('starts the new file at its beginning', () async {
        await playToTheEndOfTheFirstFile();
        final atHandOver = <Duration>[];
        backend.currentIndexes.listen((_) => atHandOver.add(backend.position));
        handOver();
        await _settle();
        expect(player.position, greaterThan(_s(9)), reason: 'the old clock');
        expect(indexes, [1]);
        expect(atHandOver, [Duration.zero]);
        expect(backend.position, Duration.zero);
      });

      test('counts on by itself until a correct report arrives', () async {
        await playToTheEndOfTheFirstFile();
        await backend.setSpeed(2);
        await _settle();
        handOver();
        await _settle();
        clock.advance(_s(2));
        expect(backend.position, _s(4));
        expect(positions.last, lessThan(_s(4)));
        player.emit(
          player.playbackEvent.copyWith(
            updateTime: clock.now(),
            updatePosition: const Duration(milliseconds: 4100),
          ),
        );
        await _settle();
        expect(backend.position, const Duration(milliseconds: 4100));
        clock.advance(_s(1));
        expect(backend.position, const Duration(milliseconds: 6100));
      });

      test('a seek afterwards goes where it was asked to', () async {
        await playToTheEndOfTheFirstFile();
        handOver();
        await _settle();
        await backend.seek(1, _s(12));
        await _settle();
        expect(backend.position, _s(12));
      });
    });

    group('positions', () {
      test('every 200 ms while sounding, never while paused', () async {
        start();
        await backend.load(_sources);
        positions.clear();
        await backend.play();
        clock.advance(const Duration(milliseconds: 1000));
        expect(positions, hasLength(5));
        expect(positions.last, const Duration(milliseconds: 1000));
        await backend.pause();
        positions.clear();
        clock.advance(_s(2));
        expect(positions, isEmpty);
      });

      test('follow the speed', () async {
        start();
        await backend.load(_sources);
        await backend.setSpeed(2.0);
        await backend.play();
        clock.advance(_s(2));
        expect(backend.position, _s(4));
      });
    });

    group('errors', () {
      test(
        'a missing first file: fileMissing for that file, failed, no throw',
        () async {
          start(broken: {_b});
          existing.remove(_b);
          await backend.load(_sources, index: 1);
          expect(errors.single.kind, BackendErrorKind.fileMissing);
          expect(errors.single.fileIndex, 1);
          expect(backend.status, const BackendStatus(BackendPhase.failed));
          expect(indexes, [1]);
          expect(order, [
            'status loading',
            'error fileMissing',
            'status failed',
          ]);
        },
      );

      for (final doc in [
        'content://docs/tree/x/document/story.m4b',
        'bookmark:0f8fad5b-d9cb-469f-a165-70867728950e',
        'bookmark:0f8fad5b-d9cb-469f-a165-70867728950e/Disc%201/01.mp3',
      ]) {
        test('a linked document that fails to load is fileMissing: '
            '${doc.split(':').first}', () async {
          start(broken: {doc});
          await backend.load([BackendSource(doc)]);
          expect(errors.single.kind, BackendErrorKind.fileMissing);
          expect(errors.single.fileIndex, 0);
          expect(errors.single.message, '(0)', reason: 'no name of a file');
        });
      }

      test('an existing file that fails is a decode error', () async {
        start(broken: {_a});
        await backend.load(_sources);
        expect(errors.single.kind, BackendErrorKind.decode);
        expect(errors.single.fileIndex, 0);
      });

      test('a file failing at the hand-over names that file', () async {
        start(broken: {_b});
        existing.remove(_b);
        await backend.load(_sources, position: _s(9));
        await backend.play();
        clock.advance(_s(2));
        await _settle();
        expect(errors.single, isA<BackendError>());
        expect(errors.single.kind, BackendErrorKind.fileMissing);
        expect(errors.single.fileIndex, 1);
        expect(backend.status, const BackendStatus(BackendPhase.failed));
        expect(backend.currentIndex, 1);
        expect(player.playing, isFalse, reason: 'paused on failure');
        expect(order.sublist(order.length - 2), [
          'error fileMissing',
          'status failed',
        ]);
      });

      test('the abort code is an interruption', () async {
        start();
        await backend.load(_sources);
        player.emitState(ProcessingState.idle, errorCode: justAudioAbortCode);
        await _settle();
        expect(errors.single.kind, BackendErrorKind.interrupted);
      });

      test('a remote source that fails is unknown', () async {
        start();
        await backend.load(const [BackendSource('https://example.org/a.mp3')]);
        player.emitState(ProcessingState.idle, errorCode: 0);
        await _settle();
        expect(errors.single.kind, BackendErrorKind.unknown);
      });

      test(
        'an interrupted load not caused by the backend is an interruption',
        () async {
          start();
          final hold = player.holdLoads = Completer<void>();
          final loading = backend.load(_sources);
          await _settle();
          // Someone else (the platform) starts a load behind our back.
          unawaited(
            player
                .setSources(
                  [_c],
                  initialIndex: 0,
                  initialPosition: Duration.zero,
                )
                .then((_) {}, onError: (Object _) {}),
          );
          hold.complete();
          await loading;
          expect(errors.single.kind, BackendErrorKind.interrupted);
          expect(backend.status.phase, BackendPhase.failed);
        },
      );

      test(
        'the failed state persists until a seek; a seek reloads and retries',
        () async {
          start(broken: {_b});
          await backend.load(_sources, index: 1);
          player.emitState(ProcessingState.idle, errorCode: 0);
          await _settle();
          expect(errors, hasLength(1), reason: 'emitted once per failure');
          player.broken.clear();
          player.calls.clear();
          await backend.seek(1, _s(3));
          expect(
            player.calls.first,
            'setSources([$_a, $_b, $_c], 1, ${_s(3)})',
          );
          expect(backend.status, const BackendStatus(BackendPhase.ready));
          expect(backend.position, _s(3));
        },
      );

      test(
        'a seek out of failed into a file that still fails stays failed',
        () async {
          start(broken: {_b});
          await backend.load(_sources, index: 1);
          await backend.seek(1, Duration.zero);
          expect(errors, hasLength(2));
          expect(backend.status.phase, BackendPhase.failed);
          await backend.seek(0, _s(2));
          expect(backend.status, const BackendStatus(BackendPhase.ready));
          expect(backend.currentIndex, 0);
        },
      );
    });

    group('generation guard', () {
      test('late events of a superseded load are never emitted', () async {
        start();
        await backend.load(_sources, index: 2);
        final hold = player.holdLoads = Completer<void>();
        statuses.clear();
        indexes.clear();
        durations.clear();
        final second = backend.load(const [BackendSource(_a)]);
        // The old list's player keeps talking while the new load is pending.
        player.emitState(ProcessingState.ready, index: 2, duration: _s(31));
        player.emitState(ProcessingState.completed, index: 2);
        await _settle();
        expect(durations, isEmpty);
        expect(indexes, isEmpty);
        expect(statuses, [const BackendStatus(BackendPhase.loading)]);
        hold.complete();
        await second;
        expect(indexes, [0]);
        expect(durations, [FileDuration(0, _s(10))]);
      });

      test(
        'a superseded load completes quietly; only the newest one reports',
        () async {
          start();
          final hold = player.holdLoads = Completer<void>();
          final first = backend.load(_sources, index: 2);
          await _settle();
          final second = backend.load(const [BackendSource(_b)]);
          player.holdLoads = null;
          hold.complete();
          await Future.wait([first, second]);
          expect(errors, isEmpty);
          expect(indexes, [0]);
          expect(durations, [FileDuration(0, _s(20))]);
          expect(backend.status, const BackendStatus(BackendPhase.ready));
        },
      );

      test('stop during a load ends it quietly', () async {
        start();
        player.holdLoads = Completer<void>();
        final loading = backend.load(_sources);
        await _settle();
        await backend.stop();
        await loading.timeout(const Duration(seconds: 1));
        expect(backend.status, BackendStatus.idle);
        expect(errors, isEmpty);
      });
    });

    group('seek', () {
      test(
        'across files keeps playing and reports the new file once',
        () async {
          start();
          await backend.load(_sources);
          await backend.play();
          indexes.clear();
          positions.clear();
          await backend.seek(2, _s(5));
          await _settle();
          expect(player.calls.last, 'seek(2, ${_s(5)})');
          expect(indexes, [2]);
          expect(positions.first, _s(5));
          expect(backend.status.isSounding, isTrue);
        },
      );

      test(
        'a stale event of the old file does not move the index back',
        () async {
          start();
          await backend.load(_sources);
          player.seekReportsLate = true;
          await backend.seek(2, _s(5));
          player.emitState(ProcessingState.ready, index: 0);
          await _settle();
          expect(backend.currentIndex, 2);
          // Once the player reports the new file, its events count again.
          player.emitState(ProcessingState.ready, index: 2);
          await _settle();
          player.emitState(ProcessingState.ready, index: 1);
          await _settle();
          expect(backend.currentIndex, 1);
        },
      );

      test('the guard against stale events lapses after a second', () async {
        start();
        await backend.load(_sources);
        player.seekReportsLate = true;
        await backend.seek(2, _s(5));
        clock.advance(const Duration(milliseconds: 1001));
        player.emitState(ProcessingState.ready, index: 1);
        await _settle();
        expect(backend.currentIndex, 1);
      });

      test('out of completed goes back to ready, paused', () async {
        start();
        await backend.load(_sources, index: 2, position: _s(29));
        await backend.play();
        clock.advance(_s(2));
        await _settle();
        expect(backend.status.phase, BackendPhase.completed);
        await backend.seek(0, _s(1));
        await _settle();
        expect(backend.status, const BackendStatus(BackendPhase.ready));
        expect(backend.currentIndex, 0);
      });
    });

    group('speed and volume', () {
      test('speed goes to the player; pitch is never touched', () async {
        start();
        await backend.load(_sources);
        await backend.setSpeed(1.75);
        expect(player.calls.last, 'setSpeed(1.75)');
        expect(player.calls.where((c) => c.contains('Pitch')), isEmpty);
      });

      test(
        'Android: volume above 1 is full scale plus loudness boost',
        () async {
          start();
          expect(backend.maxVolume, 2.0);
          await backend.load(_sources);
          await backend.setVolume(2.0);
          expect(player.volume, 1.0);
          expect(player.boostDb, closeTo(6.02, 0.01));
          await backend.setVolume(0.4);
          expect(player.volume, 0.4);
          expect(player.boostDb, 0);
        },
      );

      test('iOS: maxVolume is 1.0 and the boost is never used', () async {
        start(boost: false);
        expect(backend.maxVolume, 1.0);
        await backend.load(_sources);
        await expectLater(backend.setVolume(1.5), throwsArgumentError);
        await backend.setVolume(0.5);
        expect(
          player.calls.where((c) => c.startsWith('setBoostGain')),
          isEmpty,
        );
      });

      test('boostDecibels', () {
        expect(boostDecibels(1.0), 0);
        expect(boostDecibels(0.5), 0);
        expect(boostDecibels(2.0), closeTo(6.0206, 0.0001));
      });
    });

    test('dispose releases the player once and closes the streams', () async {
      start();
      await backend.load(_sources);
      final done = Completer<void>();
      backend.positions.listen(null, onDone: done.complete);
      await backend.dispose();
      await backend.dispose();
      await done.future;
      expect(player.disposed, isTrue);
      expect(player.calls.where((c) => c == 'dispose'), hasLength(1));
      await expectLater(backend.seek(0, Duration.zero), throwsStateError);
      await expectLater(backend.setSpeed(1), throwsStateError);
    });

    test('localPathOf tells local paths from remote URIs', () {
      expect(JustAudioBackend.localPathOf('/a/b.mp3'), '/a/b.mp3');
      expect(JustAudioBackend.localPathOf('file:///a/b.mp3'), '/a/b.mp3');
      expect(JustAudioBackend.localPathOf('https://x/b.mp3'), isNull);
    });
  });
}
