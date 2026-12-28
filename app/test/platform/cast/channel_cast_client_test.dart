@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/cast/cast_receiver_config.dart';
import 'package:golpo/platform/cast/channel_cast_client.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel(ChannelCastClient.channelName);

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> pushDevices(List<Map<String, String>> devices) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('devices', devices)),
        (_) {},
      );

  test(
    'start sends the receiver app id and lists what native reports',
    () async {
      final calls = <String>[];
      Object? startArguments;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'startDiscovery') {
          startArguments = call.arguments;
          return 'scanning';
        }
        return null;
      });
      final client = ChannelCastClient(channel);
      await client.startDiscovery();
      expect(client.discoveryState, CastDiscoveryState.scanning);
      expect(startArguments, {'appId': CastReceiverConfig.appId});
      final seen = <List<RemoteDevice>>[];
      client.devicesChanges.listen(seen.add);
      await pushDevices([
        {'id': 'k', 'name': 'Kitchen'},
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(client.devices, const [RemoteDevice(id: 'k', name: 'Kitchen')]);
      await client.stopDiscovery();
      expect(calls, ['startDiscovery', 'stopDiscovery']);
      expect(client.devices, isEmpty);
      await pushDevices([
        {'id': 'late', 'name': 'Late'},
      ]);
      expect(client.devices, isEmpty);
      expect(client.discoveryState, CastDiscoveryState.idle);
    },
  );

  test('unavailable answer and a missing channel report unavailable', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => 'unavailable');
    final unavailable = ChannelCastClient(channel);
    await unavailable.startDiscovery();
    expect(unavailable.discoveryState, CastDiscoveryState.unavailable);

    messenger.setMockMethodCallHandler(channel, null);
    final missing = ChannelCastClient(channel);
    await missing.startDiscovery();
    expect(missing.discoveryState, CastDiscoveryState.unavailable);
    expect(missing.devices, isEmpty);
  });

  test('the end of a leftover session is asked for and read', () async {
    MethodCall? asked;
    Object? answer;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked = call;
      final now = answer;
      if (now is PlatformException) throw now;
      return now;
    });
    final client = ChannelCastClient(channel);
    for (final expected in CastLeftover.values) {
      answer = expected.name;
      expect(await client.endLeftover(), expected);
    }
    expect(asked!.method, 'endLeftover');
    expect(asked!.arguments, {'appId': CastReceiverConfig.appId});
    answer = PlatformException(code: 'failed');
    expect(await client.endLeftover(), CastLeftover.unconfirmed);
    messenger.setMockMethodCallHandler(channel, null);
    expect(await client.endLeftover(), CastLeftover.none);
  });

  test(
    'a receiver address is asked for by id and is null when not known',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async =>
            (call.arguments as Map)['id'] == 'k' ? '192.168.1.7' : null,
      );
      final client = ChannelCastClient(channel);
      expect(await client.receiverAddress('k'), '192.168.1.7');
      expect(await client.receiverAddress('b'), isNull);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await client.receiverAddress('k'), isNull);
    },
  );

  test('session calls without a platform answer throw UnsupportedError', () {
    messenger.setMockMethodCallHandler(channel, null);
    expect(ChannelCastClient(channel).play, throwsUnsupportedError);
  });

  group('a session', () {
    late ChannelCastClient client;
    late List<MethodCall> calls;
    late Map<String, Future<Object?> Function()> answers;
    late List<RemoteConnection> connections;
    late List<RemoteStatus> statuses;

    const kitchen = RemoteDevice(id: 'k', name: 'Kitchen');
    const bedroom = RemoteDevice(id: 'b', name: 'Bedroom');
    const good = {
      'positionMs': 1500,
      'playing': true,
      'rate': 1.5,
      'volume': 0.4,
      'item': 'buffering',
      'url': 'http://phone.test/s/t/0',
      'durationMs': 60000,
    };

    Future<void> push(String method, Object? arguments) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          (_) {},
        );
    int session() =>
        (calls.lastWhere((c) => c.method == 'connect').arguments
                as Map)['session']
            as int;
    Future<void> connection(String state, {int? of}) =>
        push('connection', {'session': of ?? session(), 'state': state});
    Future<void> status(Object? value, {int? of}) =>
        push('status', {'session': of ?? session(), 'status': value});

    Matcher fails(String code) =>
        throwsA(isA<CastCallException>().having((e) => e.code, 'code', code));

    setUp(() async {
      calls = [];
      answers = {};
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        final answer = answers[call.method];
        if (answer != null) return answer();
        return call.method == 'startDiscovery' ? 'scanning' : null;
      });
      client = ChannelCastClient(channel);
      addTearDown(client.dispose);
      connections = [];
      statuses = [];
      client.connectionChanges.listen(connections.add);
      client.status.listen(statuses.add);
      await client.startDiscovery();
      await pushDevices([
        {'id': 'k', 'name': 'Kitchen'},
        {'id': 'b', 'name': 'Bedroom'},
      ]);
      calls.clear();
    });

    test(
      'is connected once, whichever of event and answer comes first',
      () async {
        await client.connect('k');
        expect(client.connected, kitchen);
        expect(client.connection, RemoteConnection.connected);
        await connection('connected');
        await pumpEventQueue();
        expect(connections, [RemoteConnection.connected]);
      },
    );

    test('a receiver in use by another app is a busy one, not taken', () async {
      answers['connect'] = () => throw PlatformException(code: 'busy');
      await expectLater(
        client.connect('k'),
        throwsA(isA<RemoteReceiverBusy>()),
      );
      expect(calls.single.arguments, {'session': session(), 'id': 'k'});
      expect(client.connected, isNull);
      expect(client.connection, RemoteConnection.disconnected);
    });

    test('taking a busy receiver over says so to native', () async {
      await client.connect('k', takeOver: true);
      expect(calls.single.arguments, {
        'session': session(),
        'id': 'k',
        'takeOver': true,
      });
      expect(client.connected, kitchen);
    });

    test('is not started on a receiver that is not listed', () async {
      await expectLater(client.connect('gone'), fails('notFound'));
      expect(calls, isEmpty);
    });

    test('that fails to start leaves nothing and hides the message', () async {
      answers['connect'] = () => throw PlatformException(
        code: 'timeout',
        message: 'http://phone.test/s/secret/0 Kitchen',
      );
      Object? error;
      try {
        await client.connect('k');
      } on Object catch (e) {
        error = e;
      }
      expect('$error', 'CastCallException(connect: timeout)');
      expect(client.connected, isNull);
      // Its late events are not heard.
      await connection('connected');
      await status(good);
      await pumpEventQueue();
      expect(connections, isEmpty);
      expect(statuses, isEmpty);
    });

    test('that ends before the answer is not connected', () async {
      final answer = Completer<Object?>();
      answers['connect'] = () => answer.future;
      final result = expectLater(client.connect('k'), fails('ended'));
      await pumpEventQueue();
      await connection('connected');
      await connection('disconnected');
      answer.complete(null);
      await result;
      expect(client.connection, RemoteConnection.disconnected);
    });

    test('ignores what comes late from the one before', () async {
      await client.connect('k');
      final old = session();
      await client.connect('b');
      await connection('disconnected', of: old);
      await status(good, of: old);
      await pumpEventQueue();
      expect(client.connected, bedroom);
      expect(statuses, isEmpty);
      expect(connections, [
        RemoteConnection.connected,
        RemoteConnection.disconnected,
        RemoteConnection.connected,
      ]);
    });

    test('drops, comes back and ends; double events count once', () async {
      await client.connect('k');
      final devices = <List<RemoteDevice>>[];
      client.devicesChanges.listen(devices.add);
      await connection('reconnecting');
      await connection('reconnecting');
      expect(client.connected, kitchen);
      await status(good);
      await connection('connected');
      await connection('disconnected');
      await connection('disconnected');
      await connection('connected');
      await pumpEventQueue();
      expect(connections, [
        RemoteConnection.connected,
        RemoteConnection.reconnecting,
        RemoteConnection.connected,
        RemoteConnection.disconnected,
      ]);
      expect(statuses, isEmpty);
      expect(client.connected, isNull);
      expect(devices, [
        [kitchen, bedroom],
      ], reason: 'told once when the session ends');
    });

    test('keeps its receiver listed after discovery stopped', () async {
      await client.connect('k');
      await client.stopDiscovery();
      expect(client.devices, [kitchen]);
      await connection('disconnected');
      expect(client.devices, isEmpty);
    });

    test('reports statuses and drops malformed ones', () async {
      await client.connect('k');
      await status(good);
      await status({...good, 'url': null, 'durationMs': -1, 'rate': 1});
      await status({...good, 'url': 'http://[broken'});
      for (final bad in <Object?>[
        null,
        'text',
        const <String, Object?>{},
        {...good, 'positionMs': -1},
        {...good, 'positionMs': '3'},
        {...good, 'playing': null},
        {...good, 'rate': 0},
        {...good, 'rate': double.nan},
        {...good, 'volume': double.infinity},
        {...good, 'item': 'dancing'},
      ]) {
        await status(bad);
      }
      await push('status', 'text');
      await push('connection', null);
      await connection('dancing');
      await push('unknown', null);
      await pumpEventQueue();
      expect(statuses, hasLength(3));
      final first = statuses.first;
      expect(first.position, const Duration(milliseconds: 1500));
      expect(first.playing, isTrue);
      expect(first.rate, 1.5);
      expect(first.volume, 0.4);
      expect(first.item, RemoteItemState.buffering);
      expect(first.url, Uri.parse('http://phone.test/s/t/0'));
      expect(first.duration, const Duration(minutes: 1));
      expect(statuses[1].url, isNull);
      expect(statuses[1].duration, isNull);
      expect(statuses[2].url, isNotNull, reason: "another app's item");
      expect(client.connection, RemoteConnection.connected);
    });

    test('sends every call with its arguments', () async {
      await client.load(
        Uri.parse('http://phone.test/s/t/0'),
        const Duration(seconds: 5),
        contentType: 'audio/mpeg',
      );
      await client.load(Uri.parse('http://phone.test/1'), Duration.zero);
      await client.play();
      await client.pause();
      await client.seek(const Duration(seconds: 7));
      await client.setRate(1.5);
      await client.setVolume(0.3);
      await client.disconnect(stopReceiver: false);
      expect(
        [for (final c in calls) (c.method, c.arguments)].toString(),
        [
          (
            'load',
            {
              'url': 'http://phone.test/s/t/0',
              'positionMs': 5000,
              'contentType': 'audio/mpeg',
            },
          ),
          ('load', {'url': 'http://phone.test/1', 'positionMs': 0}),
          ('play', null),
          ('pause', null),
          ('seek', {'positionMs': 7000}),
          ('setRate', {'rate': 1.5}),
          ('setVolume', {'volume': 0.3}),
          ('disconnect', {'stopReceiver': false}),
        ].toString(),
      );
    });

    test('answers a status request with null, a status or a failure', () async {
      expect(await client.requestStatus(), isNull);
      answers['requestStatus'] = () async => good;
      expect((await client.requestStatus())!.rate, 1.5);
      answers['requestStatus'] = () async => {'positionMs': 1};
      await expectLater(client.requestStatus(), fails('malformed'));
      answers['requestStatus'] = () =>
          throw PlatformException(code: 'notConnected');
      await expectLater(client.requestStatus(), fails('notConnected'));
    });

    test('is over after a disconnect, also an unconfirmed one', () async {
      await client.connect('k');
      answers['disconnect'] = () => throw PlatformException(code: 'timeout');
      await expectLater(client.disconnect(), fails('timeout'));
      expect(client.connected, isNull);
      await pumpEventQueue();
      expect(connections.last, RemoteConnection.disconnected);
    });

    test('says nothing after dispose', () async {
      await client.connect('k');
      final of = session();
      await client.dispose();
      await connection('disconnected', of: of);
      await status(good, of: of);
      await pumpEventQueue();
      expect(statuses, isEmpty);
    });
  });
}
