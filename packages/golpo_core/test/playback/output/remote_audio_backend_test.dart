@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/contract_testing.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _a = BackendSource('/a.mp3');
const _b = BackendSource('/b.mp3');
const _kitchen = RemoteDevice(id: 'k', name: 'Kitchen');

Duration _s(int s) => Duration(seconds: s);

void main() {
  late FakeClock clock;
  late SimulatedCastReceiver receiver;
  late FakeCastClient client;

  RemoteAudioBackend make() {
    clock = FakeClock();
    receiver = SimulatedCastReceiver(
      clock,
      durations: {'a.mp3': _s(60), 'b.mp3': _s(90)},
    );
    client = FakeCastClient(receiver: receiver)
      ..addDevice(_kitchen)
      ..connected = _kitchen
      ..restoreConnection();
    return RemoteAudioBackend(
      transport: client,
      receiver: _kitchen,
      addresses: FakeRemoteMediaAddresses(),
      clock: clock,
    );
  }

  Future<void> elapse(Duration by) async {
    const step = Duration(milliseconds: 200);
    for (var left = by; left > Duration.zero; left -= step) {
      clock.advance(step);
      await pumpEventQueue(times: 5);
    }
  }

  audioBackendContract(
    'RemoteAudioBackend',
    make,
    sources: const [_a, _b],
    elapse: elapse,
  );
  updatableAudioBackendContract(
    'RemoteAudioBackend',
    make,
    sources: const [_a, _b],
    moved: const [BackendSource('/moved/a.mp3'), BackendSource('/moved/b.mp3')],
    elapse: elapse,
  );
  audioBackendContract(
    'OutputAudioBackend on the phone',
    () => OutputAudioBackend(FakeAudioBackend(clock = FakeClock())),
    sources: const [_a, _b],
    elapse: (d) async => clock.advance(d),
  );

  test('a file is loaded with the content type of its format', () async {
    final backend = make();
    await backend.load(const [BackendSource('/books/a/1.m4b')]);
    expect(client.loadedContentType, 'audio/mp4');
    await backend.load(const [BackendSource('/books/a/noextension')]);
    expect(client.loadedContentType, isNull);
  });

  group('reports', () {
    late RemoteAudioBackend backend;
    late int moves;

    Future<void> playing({Duration at = const Duration(seconds: 20)}) async {
      backend = make();
      moves = 0;
      backend.externalMoves.listen((_) => moves++);
      await backend.load([_a, _b], position: at);
      await backend.play();
      await pumpEventQueue();
      expect(backend.status.isSounding, isTrue);
    }

    test(
      'a late report from before a seek does not move the position',
      () async {
        await playing();
        final late = receiver.status!;
        await backend.seek(0, _s(50));
        client.report(late);
        expect(backend.position, _s(50));
        await pumpEventQueue();
        expect(backend.position, _s(50));
        expect(moves, 0);
        // It asked, and was answered with the truth.
        expect(client.calls.last, 'requestStatus');
      },
    );

    test('a report during a seek is not believed', () async {
      await playing();
      final late = receiver.status!;
      client.gate = (call) async {
        if (call == 'seek') client.report(late);
      };
      await backend.seek(0, _s(50));
      await pumpEventQueue();
      expect(backend.position, _s(50));
      expect(moves, 0);
    });

    test('a late paused report does not pause', () async {
      backend = make();
      await backend.load([_a]);
      final paused = receiver.status!;
      await backend.play();
      final statuses = <BackendStatus>[];
      backend.statuses.listen(statuses.add);
      client.report(paused);
      await pumpEventQueue();
      expect(statuses, isEmpty);
      expect(backend.status.playing, isTrue);
    });

    test('the end of the previous file reported late skips nothing', () async {
      await playing(at: _s(58));
      await elapse(_s(4));
      expect(backend.currentIndex, 1);
      final at = backend.position;
      client.report(
        RemoteStatus(
          position: Duration.zero,
          playing: false,
          item: RemoteItemState.finished,
          url: FakeRemoteMediaAddresses.uriOf(0, _a.location),
        ),
      );
      await pumpEventQueue();
      expect(backend.currentIndex, 1);
      expect(backend.position, at);
      expect(backend.status.isSounding, isTrue);
    });

    test('a seek and a pause made on the speaker are followed', () async {
      await playing();
      receiver.seek(_s(5));
      await pumpEventQueue();
      expect(backend.position, _s(5));
      expect(moves, 1);
      receiver.pause();
      await pumpEventQueue();
      expect(backend.status, const BackendStatus(BackendPhase.ready));
    });

    test('a silent receiver cannot carry the position away', () async {
      await playing();
      receiver.reporting = false;
      client.refuse.add('requestStatus');
      await elapse(_s(20));
      expect(
        backend.position,
        lessThanOrEqualTo(_s(20) + CastSessionLimits.statusSilence),
      );
      client.refuse.clear();
      await elapse(_s(5));
      expect(
        (backend.position - receiver.position).abs(),
        lessThanOrEqualTo(_s(1)),
      );
    });

    test('a receiver that opens the file at its start is corrected', () async {
      backend = make();
      receiver.ignoresStartPosition = true;
      await backend.load([_a], position: _s(20));
      await backend.play();
      await pumpEventQueue();
      expect(receiver.position, _s(20));
      expect(backend.position, _s(20));
    });
  });

  group('commands', () {
    test('a pause while the next file opens leaves it paused', () async {
      final backend = make();
      await backend.load([_a, _b], position: _s(59));
      await backend.play();
      Future<void>? pause;
      client.gate = (call) async {
        if (call == 'load') pause ??= backend.pause();
      };
      await elapse(_s(3));
      await pause;
      expect(backend.currentIndex, 1);
      expect(backend.status, const BackendStatus(BackendPhase.ready));
      expect(receiver.isPlaying, isFalse);
    });

    test('a pause at the moment a file ends is kept', () async {
      final backend = make();
      await backend.load([_a, _b], position: _s(59));
      await backend.play();
      final pause = backend.pause();
      clock.advance(_s(1));
      await pause;
      await elapse(_s(2));
      expect(backend.status.playing, isFalse);
      expect(receiver.isPlaying, isFalse);
    });

    test('the last file ends in completed; a seek opens it again', () async {
      final backend = make();
      await backend.load([_a], position: _s(59));
      await backend.play();
      await elapse(_s(2));
      expect(backend.status.phase, BackendPhase.completed);
      expect(backend.position, _s(60));
      await backend.seek(0, _s(10));
      await backend.play();
      expect(receiver.isPlaying, isTrue);
      expect(receiver.position, _s(10));
    });

    test(
      'a refused play shows paused, a refused pause shows playing',
      () async {
        final backend = make();
        await backend.load([_a]);
        client.refuse.add('play');
        await backend.play();
        expect(backend.status.playing, isFalse);
        client.refuse
          ..clear()
          ..add('pause');
        await backend.play();
        await backend.pause();
        expect(receiver.isPlaying, isTrue);
        expect(backend.status.playing, isTrue);
      },
    );

    test('a command without an answer ends after the limit', () async {
      final backend = make();
      await backend.load([_a]);
      client.gate = (_) => Future.delayed(const Duration(days: 1));
      final play = backend.play();
      for (var i = 0; i < 3; i++) {
        await pumpEventQueue();
        clock.advance(CastSessionLimits.commandTimeout);
      }
      await play;
      expect(backend.status.playing, isFalse);
    });

    test('a file the receiver gives up is an error at the position', () async {
      final backend = make();
      final errors = <BackendError>[];
      backend.errors.listen(errors.add);
      await backend.load([_a], position: _s(20));
      await backend.play();
      receiver.fail();
      await pumpEventQueue();
      expect(backend.status.phase, BackendPhase.failed);
      expect(backend.position, _s(20));
      expect(errors, hasLength(1));
      await backend.seek(0, _s(20));
      await backend.play();
      expect(receiver.isPlaying, isTrue);
    });

    test('the speed is sent again for the next file', () async {
      final backend = make();
      await backend.setSpeed(1.5);
      await backend.load([_a, _b], position: _s(57));
      await backend.play();
      await elapse(_s(4));
      expect(backend.currentIndex, 1);
      expect(receiver.rate, 1.5);
      expect(backend.reportedRate, 1.5);
    });
  });
}
