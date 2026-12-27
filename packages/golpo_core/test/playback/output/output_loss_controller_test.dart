@Tags(['audio-output'])
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _book = 'book';

LocalOutput _speaker({bool current = false}) => LocalOutput(
  id: 'speaker',
  route: OutputRoute.phoneSpeaker,
  isCurrent: current,
);
LocalOutput _buds({bool current = false}) => LocalOutput(
  id: 'buds',
  route: const OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
  isCurrent: current,
);
LocalOutput _wired({bool current = false}) => LocalOutput(
  id: 'wired',
  route: const OutputRoute(kind: OutputKind.wiredHeadphones),
  isCurrent: current,
);

final class _Transport implements RemoteTransport {
  final _changes = StreamController<List<RemoteDevice>>.broadcast();
  @override
  List<RemoteDevice> devices = const [];
  @override
  RemoteDevice? connected;

  /// The receivers found now and the session; publishes the change.
  void set(List<RemoteDevice> value, {RemoteDevice? session}) {
    devices = value;
    connected = session;
    _changes.add(value);
  }

  @override
  Stream<List<RemoteDevice>> get devicesChanges => _changes.stream;
  @override
  RemoteConnection get connection => connected == null
      ? RemoteConnection.disconnected
      : RemoteConnection.connected;
  @override
  Stream<RemoteConnection> get connectionChanges => const Stream.empty();
  @override
  Future<RemoteStatus?> requestStatus() async => null;
  @override
  Stream<RemoteStatus> get status => const Stream.empty();
  @override
  Future<void> connect(String id, {bool takeOver = false}) async {}
  @override
  Future<void> load(Uri url, Duration position, {String? contentType}) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> disconnect({bool stopReceiver = true}) async {}
}

const _kitchen = RemoteDevice(id: 'kitchen', name: 'Kitchen');

final class _Rig {
  _Rig(
    List<LocalOutput> outputs, {
    OutputPlatform platform = OutputPlatform.android,
    this.transport,
  }) : port = FakeLocalOutputPort(outputs) {
    source.add(
      const PlayableBook(
        id: _book,
        title: 'Book',
        files: [
          PlayableFile(
            index: 0,
            location: '/books/book/1.mp3',
            duration: Duration(hours: 1),
          ),
        ],
      ),
    );
    backend = FakeAudioBackend(
      clock,
      durations: {'/books/book/1.mp3': const Duration(hours: 1)},
    );
    engine = PlaybackEngine(
      backend: backend,
      store: FakePlaybackStore(clock, {
        _book: const Duration(hours: 1).inMilliseconds,
      }),
      source: source,
      clock: clock,
    );
    coordinator = DefaultOutputCoordinator(
      platform: platform,
      local: port,
      remote: transport,
    );
    loss = OutputLossController(engine: engine, coordinator: coordinator);
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final FakeLocalOutputPort port;
  final _Transport? transport;
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final DefaultOutputCoordinator coordinator;
  late final OutputLossController loss;
  final lost = <OutputChoice>[];

  Future<void> playing() async {
    await coordinator.start();
    coordinator.lostOutputs.listen(lost.add);
    loss.start();
    await engine.load(_book);
    await engine.play();
    await engine.seek(const Duration(minutes: 12));
    await pumpEventQueue();
    expect(engine.state.status, PlaybackStatus.playing);
  }

  Future<void> settle() async {
    await pumpEventQueue();
    await loss.idle;
    await pumpEventQueue();
  }

  PlaybackStatus get status => engine.state.status;

  Future<void> dispose() async {
    await loss.dispose();
    await coordinator.dispose();
    await engine.dispose();
  }
}

void main() {
  group('Android local outputs', () {
    test(
      'the current Bluetooth device disconnects: pause, no switch',
      () async {
        final r = _Rig([_speaker(), _buds(current: true)]);
        await r.playing();
        r.port.outputsNow = [_speaker(current: true)];
        await r.settle();
        expect(r.lost.map((c) => c.id), ['local:buds']);
        expect(r.status, PlaybackStatus.paused);
        expect(r.backend.status.playing, isFalse);
        expect(r.engine.state.position, const Duration(minutes: 12));
        expect(r.coordinator.current?.kind, OutputKind.phoneSpeaker);
        expect(r.port.switches, isEmpty);
        await r.dispose();
      },
    );

    test(
      'wired headphones unplugged: pause; reconnecting does not resume',
      () async {
        final r = _Rig([_speaker(), _wired(current: true)]);
        await r.playing();
        r.port.outputsNow = [_speaker(current: true)];
        await r.settle();
        expect(r.status, PlaybackStatus.paused);
        r.port.outputsNow = [_speaker(), _wired(current: true)];
        await r.settle();
        expect(r.status, PlaybackStatus.paused);
        expect(r.lost, hasLength(1));
        await r.dispose();
      },
    );

    test(
      'a device connects and the platform routes to it: keeps playing',
      () async {
        final r = _Rig([_speaker(current: true)]);
        await r.playing();
        r.port.outputsNow = [_speaker(), _buds(current: true)];
        await r.settle();
        expect(r.lost, isEmpty);
        expect(r.status, PlaybackStatus.playing);
        expect(r.coordinator.current?.route.name, 'Buds');
        await r.dispose();
      },
    );

    test(
      'a newer device takes over while the old stays listed: no loss',
      () async {
        final r = _Rig([_speaker(), _buds(current: true), _wired()]);
        await r.playing();
        r.port.outputsNow = [_speaker(), _buds(), _wired(current: true)];
        await r.settle();
        expect(r.lost, isEmpty);
        expect(r.status, PlaybackStatus.playing);
        await r.dispose();
      },
    );

    test('a non-current device disconnects: no loss', () async {
      final r = _Rig([_speaker(), _buds(current: true), _wired()]);
      await r.playing();
      r.port.outputsNow = [_speaker(), _buds(current: true)];
      await r.settle();
      expect(r.lost, isEmpty);
      expect(r.status, PlaybackStatus.playing);
      await r.dispose();
    });

    test('a deliberate switch keeps position, speed and play state', () async {
      final r = _Rig([_speaker(), _buds(current: true)]);
      await r.playing();
      await r.engine.setSpeed(1.5);
      final before = r.engine.state;
      expect(
        await r.coordinator.select('local:speaker'),
        OutputSwitchOutcome.moved,
      );
      await r.settle();
      expect(r.lost, isEmpty);
      expect(r.status, PlaybackStatus.playing);
      expect(r.engine.state.speed, 1.5);
      expect(r.engine.state.position, before.position);
      await r.dispose();
    });

    test('a disconnect while paused stays paused', () async {
      final r = _Rig([_speaker(), _buds(current: true)]);
      await r.playing();
      await r.engine.pause();
      r.port.outputsNow = [_speaker(current: true)];
      await r.settle();
      expect(r.lost, hasLength(1));
      expect(r.status, PlaybackStatus.paused);
      await r.dispose();
    });

    test('the phone itself is never lost', () async {
      final r = _Rig([_speaker(current: true)]);
      await r.playing();
      r.port.outputsNow = const [];
      await r.settle();
      expect(r.lost, isEmpty);
      expect(r.status, PlaybackStatus.playing);
      await r.dispose();
    });
  });

  test(
    'iOS: a device leaving the route list is not a loss (the system '
    'picker may have moved audio; becoming noisy handles disconnects)',
    () async {
      final r = _Rig([
        _speaker(),
        _buds(current: true),
      ], platform: OutputPlatform.ios);
      await r.playing();
      r.port.outputsNow = [_speaker(current: true)];
      await r.settle();
      expect(r.lost, isEmpty);
      expect(r.status, PlaybackStatus.playing);
      await r.dispose();
    },
  );

  group('lost Cast speaker (fake transport)', () {
    test('the session is lost: pause and the phone is current', () async {
      final transport = _Transport()
        ..devices = const [_kitchen]
        ..connected = _kitchen;
      final r = _Rig([_speaker(current: true)], transport: transport);
      await r.playing();
      expect(r.coordinator.current?.id, 'remote:kitchen');
      transport.set(const []);
      await r.settle();
      expect(r.lost.map((c) => c.id), ['remote:kitchen']);
      expect(r.status, PlaybackStatus.paused);
      expect(r.engine.state.position, const Duration(minutes: 12));
      expect(r.coordinator.current?.kind, OutputKind.phoneSpeaker);
      await r.dispose();
    });

    test('the session ends while the speaker stays online: lost too', () async {
      final transport = _Transport()
        ..devices = const [_kitchen]
        ..connected = _kitchen;
      final r = _Rig([_speaker(current: true)], transport: transport);
      await r.playing();
      transport.set(const [_kitchen]);
      await r.settle();
      expect(r.lost.map((c) => c.id), ['remote:kitchen']);
      expect(r.status, PlaybackStatus.paused);
      await r.dispose();
    });

    test('another speaker appearing is not a loss', () async {
      final transport = _Transport()
        ..devices = const [_kitchen]
        ..connected = _kitchen;
      final r = _Rig([_speaker(current: true)], transport: transport);
      await r.playing();
      transport.set(const [
        _kitchen,
        RemoteDevice(id: 'den', name: 'Den'),
      ], session: _kitchen);
      await r.settle();
      expect(r.lost, isEmpty);
      expect(r.status, PlaybackStatus.playing);
      await r.dispose();
    });

    test(
      'a local device change hidden behind a session is not a loss',
      () async {
        final transport = _Transport()
          ..devices = const [_kitchen]
          ..connected = _kitchen;
        final r = _Rig([
          _speaker(),
          _buds(current: true),
        ], transport: transport);
        await r.playing();
        r.port.outputsNow = [_speaker(current: true)];
        await r.settle();
        expect(r.lost, isEmpty);
        expect(r.status, PlaybackStatus.playing);
        await r.dispose();
      },
    );
  });

  test('after dispose a loss no longer pauses', () async {
    final r = _Rig([_speaker(), _buds(current: true)]);
    await r.playing();
    await r.loss.dispose();
    r.port.outputsNow = [_speaker(current: true)];
    await r.settle();
    expect(r.status, PlaybackStatus.playing);
    await r.coordinator.dispose();
    await r.engine.dispose();
  });
}
