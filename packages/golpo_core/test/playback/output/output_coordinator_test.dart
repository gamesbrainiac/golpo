import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _speaker = LocalOutput(
  id: 'speaker',
  route: OutputRoute.phoneSpeaker,
  isCurrent: true,
);
const _buds = LocalOutput(
  id: 'buds',
  route: OutputRoute(kind: OutputKind.bluetooth, name: 'Buds'),
);
const _tv = LocalOutput(
  id: 'tv',
  route: OutputRoute(kind: OutputKind.airPlay, name: 'TV'),
);

final class _Transport implements RemoteTransport {
  final _changes = StreamController<List<RemoteDevice>>.broadcast();
  @override
  List<RemoteDevice> devices = const [];
  @override
  RemoteDevice? connected;

  void set(List<RemoteDevice> value) {
    devices = value;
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

LocalOutput _current(LocalOutput o) =>
    LocalOutput(id: o.id, route: o.route, isCurrent: true);
LocalOutput _idle(LocalOutput o) => LocalOutput(id: o.id, route: o.route);

void main() {
  group('Android', () {
    test(
      'lists every local output, drops AirPlay, marks the current one',
      () async {
        final port = FakeLocalOutputPort([_speaker, _buds, _tv]);
        final c = DefaultOutputCoordinator(
          platform: OutputPlatform.android,
          local: port,
        );
        await c.start();
        expect(c.choices.map((r) => r.id), ['local:speaker', 'local:buds']);
        expect(c.current?.kind, OutputKind.phoneSpeaker);
        await c.dispose();
      },
    );

    test('switching to Bluetooth and back to the speaker', () async {
      final port = FakeLocalOutputPort([_idle(_speaker), _current(_buds)]);
      final c = DefaultOutputCoordinator(
        platform: OutputPlatform.android,
        local: port,
      );
      await c.start();
      expect(c.current?.kind, OutputKind.bluetooth);
      final changes = <List<OutputChoice>>[];
      c.choicesChanges.listen(changes.add);
      expect(await c.select('local:speaker'), OutputSwitchOutcome.moved);
      await pumpEventQueue();
      expect(port.switches, ['speaker']);
      expect(c.current?.kind, OutputKind.phoneSpeaker);
      expect(changes, hasLength(1));
      await c.dispose();
    });

    test(
      'older Android opens the system switcher; unknown rows fail',
      () async {
        final port = FakeLocalOutputPort([_speaker, _buds])
          ..programmatic = false;
        final c = DefaultOutputCoordinator(
          platform: OutputPlatform.android,
          local: port,
        );
        await c.start();
        expect(
          await c.select('local:buds'),
          OutputSwitchOutcome.systemSwitcherOpened,
        );
        expect(await c.select('local:nope'), OutputSwitchOutcome.failed);
        await c.dispose();
      },
    );

    test('rows follow devices appearing and disappearing', () async {
      final port = FakeLocalOutputPort([_speaker]);
      final c = DefaultOutputCoordinator(
        platform: OutputPlatform.android,
        local: port,
      );
      await c.start();
      port.outputsNow = [_speaker, _buds];
      await pumpEventQueue();
      expect(c.choices, hasLength(2));
      port.outputsNow = [_speaker];
      await pumpEventQueue();
      expect(c.choices, hasLength(1));
      await c.dispose();
    });
  });

  group('iOS', () {
    test(
      'lists the current route and this phone only, never a Cast speaker',
      () async {
        final transport = _Transport()
          ..devices = const [RemoteDevice(id: 'k', name: 'Kitchen')];
        const other = LocalOutput(
          id: 'pods',
          route: OutputRoute(kind: OutputKind.bluetooth, name: 'Pods'),
        );
        final c = DefaultOutputCoordinator(
          platform: OutputPlatform.ios,
          local: FakeLocalOutputPort([_idle(_speaker), _current(_buds), other]),
          remote: transport,
        );
        await c.start();
        expect(c.choices.map((r) => r.id), ['local:buds', 'local:speaker']);
        expect(c.current?.id, 'local:buds');
        expect(c.choices.map((r) => r.kind), isNot(contains(OutputKind.cast)));
        await c.dispose();
      },
    );

    test('no Cast row appears when the receiver reports a speaker', () async {
      final transport = _Transport();
      final c = DefaultOutputCoordinator(
        platform: OutputPlatform.ios,
        local: FakeLocalOutputPort([_speaker]),
        remote: transport,
      );
      await c.start();
      expect(c.remote, isNull);
      transport.set(const [RemoteDevice(id: 'k', name: 'Kitchen')]);
      await pumpEventQueue();
      expect(c.choices.map((r) => r.id), ['local:speaker']);
      expect(await c.select('remote:k'), OutputSwitchOutcome.failed);
      await c.dispose();
    });
  });

  group('Android Cast', () {
    test('a Cast row appears and disappears with the receiver', () async {
      final transport = _Transport();
      final c = DefaultOutputCoordinator(
        platform: OutputPlatform.android,
        local: FakeLocalOutputPort([_speaker]),
        remote: transport,
      );
      await c.start();
      transport.set(const [RemoteDevice(id: 'k', name: 'Kitchen')]);
      await pumpEventQueue();
      expect(c.choices.map((r) => r.id), contains('remote:k'));
      transport.set(const []);
      await pumpEventQueue();
      expect(c.choices.map((r) => r.id), ['local:speaker']);
      await c.dispose();
    });

    test('a remote row cannot be chosen without a session', () async {
      final transport = _Transport()
        ..devices = const [RemoteDevice(id: 'k', name: 'Kitchen')];
      final c = DefaultOutputCoordinator(
        platform: OutputPlatform.android,
        local: FakeLocalOutputPort([_speaker]),
        remote: transport,
      );
      await c.start();
      expect(await c.select('remote:k'), OutputSwitchOutcome.failed);
      await c.dispose();
    });
  });

  test('only Android offers Cast', () {
    expect(OutputPlatform.android.offersCast, isTrue);
    expect(OutputPlatform.ios.offersCast, isFalse);
  });

  test(
    'remembers the last current output per kind after it goes away',
    () async {
      final port = FakeLocalOutputPort([_idle(_speaker), _current(_buds)]);
      final c = DefaultOutputCoordinator(
        platform: OutputPlatform.android,
        local: port,
      );
      await c.start();
      port.outputsNow = [_current(_speaker)];
      await pumpEventQueue();
      expect(c.lastChoiceOfKind(OutputKind.bluetooth)?.route.name, 'Buds');
      expect(c.lastChoiceOfKind(OutputKind.phoneSpeaker)?.id, 'local:speaker');
      expect(c.lastChoiceOfKind(OutputKind.cast), isNull);
      await c.dispose();
    },
  );
}
