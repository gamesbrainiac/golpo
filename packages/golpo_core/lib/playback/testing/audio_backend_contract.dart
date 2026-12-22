/// TEST SUPPORT ONLY. Behaviour every [AudioBackend] must show, as a test
/// group to run against each implementation: the fake here and the
/// just_audio adapter in the app (`app/test/platform/audio/`).
///
/// It lives under `lib/` so other packages' tests can import it
/// (`import 'package:golpo_core/playback/contract_testing.dart';`). It is not
/// exported from `golpo_core.dart`; production code must not import it. It
/// uses `test_api` and `matcher` directly, so it runs under both `dart test`
/// and `flutter test`.
library;

import 'dart:async';

import 'package:matcher/expect.dart';
import 'package:test_api/scaffolding.dart';

import '../audio_backend.dart';

/// Registers the contract tests under a group named [name].
///
/// [sources] are at least two playable files, each at least 10 seconds long.
/// [elapse] lets [Duration] of playing time pass (the fake clock advances; a
/// real backend waits). [create] makes a fresh backend per test.
void audioBackendContract(
  String name,
  AudioBackend Function() create, {
  required List<BackendSource> sources,
  required Future<void> Function(Duration) elapse,
}) {
  group('AudioBackend contract: $name', () {
    late AudioBackend backend;
    late List<BackendStatus> statuses;
    late List<int> indexes;
    late List<FileDuration> durations;

    setUp(() {
      backend = create();
      statuses = [];
      indexes = [];
      durations = [];
      backend.statuses.listen(statuses.add);
      backend.currentIndexes.listen(indexes.add);
      backend.durations.listen(durations.add);
    });
    tearDown(() => backend.dispose());

    test('starts idle', () {
      expect(backend.status, BackendStatus.idle);
      expect(backend.position, Duration.zero);
      expect(backend.currentIndex, 0);
      expect(backend.maxVolume, greaterThanOrEqualTo(1.0));
    });

    test(
      'transport before load: play and seek throw, pause is a no-op',
      () async {
        await expectLater(backend.play(), throwsStateError);
        await expectLater(backend.seek(0, Duration.zero), throwsStateError);
        await backend.pause();
        expect(backend.status, BackendStatus.idle);
      },
    );

    test('speed and volume may be set before load', () async {
      await backend.setSpeed(1.5);
      await backend.setVolume(0.5);
    });

    test('load opens paused at the requested file and offset', () async {
      await backend.load(
        sources,
        index: 1,
        position: const Duration(seconds: 3),
      );
      expect(backend.status, const BackendStatus(BackendPhase.ready));
      expect(backend.currentIndex, 1);
      expect(backend.position, const Duration(seconds: 3));
      expect(indexes, [1]);
      expect(durations.map((d) => d.index), contains(1));
      expect(statuses.first.phase, BackendPhase.loading);
    });

    test('load rejects an empty list and a bad index', () async {
      await expectLater(backend.load([]), throwsArgumentError);
      await expectLater(backend.load(sources, index: 99), throwsRangeError);
    });

    test('play completes with status playing; play twice emits once', () async {
      await backend.load(sources);
      statuses.clear();
      await backend.play();
      await backend.play();
      expect(
        backend.status,
        const BackendStatus(BackendPhase.ready, playing: true),
      );
      expect(statuses, [
        const BackendStatus(BackendPhase.ready, playing: true),
      ]);
    });

    test('position advances while playing and holds while paused', () async {
      await backend.load(sources);
      await backend.play();
      await elapse(const Duration(seconds: 2));
      await backend.pause();
      final paused = backend.position;
      expect(paused, greaterThan(Duration.zero));
      await elapse(const Duration(seconds: 2));
      expect(backend.position, paused);
      statuses.clear();
      await backend.pause();
      expect(statuses, isEmpty);
    });

    test('seek moves file and offset and keeps the play intent', () async {
      await backend.load(sources);
      await backend.play();
      indexes.clear();
      await backend.seek(1, const Duration(seconds: 4));
      expect(backend.currentIndex, 1);
      expect(
        backend.position,
        greaterThanOrEqualTo(const Duration(seconds: 4)),
      );
      expect(backend.status.playing, isTrue);
      expect(indexes, [1]);
    });

    test('seek clamps the offset into the file', () async {
      await backend.load(sources);
      await backend.seek(0, const Duration(days: 1));
      final end = durations.lastWhere((d) => d.index == 0).duration;
      expect(backend.position, lessThanOrEqualTo(end));
      await backend.seek(0, const Duration(seconds: -5));
      expect(backend.position, Duration.zero);
    });

    test('seek outside the list throws RangeError', () async {
      await backend.load(sources);
      await expectLater(
        backend.seek(sources.length, Duration.zero),
        throwsRangeError,
      );
      await expectLater(backend.seek(-1, Duration.zero), throwsRangeError);
    });

    test(
      'setSpeed rejects zero and negative; setVolume rejects out of range',
      () async {
        await expectLater(backend.setSpeed(0), throwsArgumentError);
        await expectLater(backend.setSpeed(-1), throwsArgumentError);
        await expectLater(backend.setVolume(-0.1), throwsArgumentError);
        await expectLater(
          backend.setVolume(backend.maxVolume + 1),
          throwsArgumentError,
        );
      },
    );

    test('a second load replaces the first and starts paused', () async {
      await backend.load(sources);
      await backend.play();
      await backend.load(sources.reversed.toList());
      expect(backend.status, const BackendStatus(BackendPhase.ready));
      expect(backend.currentIndex, 0);
    });

    test('stop unloads and is idempotent', () async {
      await backend.load(sources);
      await backend.stop();
      await backend.stop();
      expect(backend.status, BackendStatus.idle);
      await expectLater(backend.play(), throwsStateError);
    });

    test(
      'dispose is idempotent, closes streams and blocks further calls',
      () async {
        final closed = Completer<void>();
        backend.statuses.listen(null, onDone: closed.complete);
        await backend.dispose();
        await backend.dispose();
        await closed.future.timeout(const Duration(seconds: 1));
        await expectLater(backend.load(sources), throwsStateError);
        await expectLater(backend.play(), throwsStateError);
      },
    );
  });
}

/// Registers the contract tests of [UpdatableAudioBackend] under a group
/// named [name]; arguments as for [audioBackendContract].
///
/// [sources] are at least two playable files, each at least 10 seconds long;
/// [moved] are the same files at other locations (same order and length).
void updatableAudioBackendContract(
  String name,
  UpdatableAudioBackend Function() create, {
  required List<BackendSource> sources,
  required List<BackendSource> moved,
  required Future<void> Function(Duration) elapse,
}) {
  group('UpdatableAudioBackend contract: $name', () {
    late UpdatableAudioBackend backend;
    late List<BackendStatus> statuses;
    late List<FileDuration> durations;

    setUp(() {
      backend = create();
      statuses = [];
      durations = [];
      backend.statuses.listen(statuses.add);
      backend.durations.listen(durations.add);
    });
    tearDown(() => backend.dispose());

    Duration lengthOf(int index) =>
        durations.lastWhere((d) => d.index == index).duration;

    test('updateSources before load throws StateError', () async {
      await expectLater(backend.updateSources(sources), throwsStateError);
    });

    test('a shorter list is refused', () async {
      await backend.load(sources);
      await expectLater(
        backend.updateSources(sources.sublist(0, 1)),
        throwsArgumentError,
      );
    });

    test('appended files play on from the last one without a gap', () async {
      await backend.load(sources.sublist(0, 1));
      await backend.seek(0, lengthOf(0) - const Duration(seconds: 1));
      await backend.play();
      statuses.clear();
      await backend.updateSources(sources);
      expect(statuses, isEmpty);
      await elapse(const Duration(seconds: 3));
      expect(backend.currentIndex, 1);
      // A platform player decodes a later file only when it enters it, so
      // its length is known by then, not at the update.
      expect(durations.map((d) => d.index), contains(1));
      expect(backend.status.isSounding, isTrue);
      expect(
        statuses.map((s) => s.phase),
        isNot(contains(BackendPhase.completed)),
      );
    });

    test('in completed it stays completed until a seek', () async {
      await backend.load(sources.sublist(0, 1));
      await backend.seek(0, lengthOf(0) - const Duration(seconds: 1));
      await backend.play();
      await elapse(const Duration(seconds: 2));
      expect(backend.status.phase, BackendPhase.completed);
      await backend.updateSources(sources);
      expect(backend.status.phase, BackendPhase.completed);
      await backend.seek(1, Duration.zero);
      await backend.play();
      expect(backend.status.isSounding, isTrue);
      expect(backend.currentIndex, 1);
    });

    test('moved locations keep the current file playing', () async {
      await backend.load(sources);
      await backend.play();
      await elapse(const Duration(seconds: 2));
      final before = backend.position;
      statuses.clear();
      await backend.updateSources(moved);
      expect(statuses, isEmpty);
      expect(backend.currentIndex, 0);
      expect(backend.position, greaterThanOrEqualTo(before));
      await elapse(const Duration(seconds: 1));
      expect(backend.status.isSounding, isTrue);
      await backend.seek(1, Duration.zero);
      expect(backend.status.phase, isNot(BackendPhase.failed));
    });
  });
}
