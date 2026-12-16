// The Android system output switcher (PLY-718) on the Dart side: strategy per
// API level, outcome mapping through a mocked method channel, the port seam
// and the deliberate-switch guard. What MediaRouter2 and the system panels do
// is only observable on a device (docs/playback-device-checklist.md).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/audio_session_adapter.dart';
import 'package:golpo/platform/audio/output_switcher.dart';
import 'package:golpo/platform/audio/route_observer.dart';
import 'package:golpo_core/golpo_core.dart';

const _channel = MethodChannel(outputSwitcherChannelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  var sdk = 36;
  Object? Function(MethodCall)? onSwitch;

  setUp(() {
    calls.clear();
    sdk = 36;
    onSwitch = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          if (call.method == 'sdkInt') return sdk;
          return onSwitch?.call(call);
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('the channel name is the documented one', () {
    expect(outputSwitcherChannelName, 'me.nafiulis.golpo/output_switcher');
  });

  group('API-level selection', () {
    test('34 and later use MediaRouter2', () {
      for (final level in [34, 35, 36, 37]) {
        expect(
          outputSwitchStrategyFor(level),
          OutputSwitchStrategy.mediaRouter2,
        );
      }
    });

    test('33 uses the media output panel', () {
      expect(
        outputSwitchStrategyFor(33),
        OutputSwitchStrategy.mediaOutputPanel,
      );
    });

    test('26 to 32 use the legacy MediaRouter and Bluetooth settings', () {
      for (final level in [26, 29, 30, 32]) {
        expect(
          outputSwitchStrategyFor(level),
          OutputSwitchStrategy.legacyRouter,
        );
      }
    });

    test('the strategy of the running level reaches the channel', () async {
      onSwitch = (_) => {'outcome': 'moved', 'via': 'x'};
      for (final (level, wire) in [
        (36, 'mediaRouter2'),
        (33, 'mediaOutputPanel'),
        (30, 'legacyRouter'),
      ]) {
        sdk = level;
        calls.clear();
        // A new switcher reads the level again (it is cached per instance).
        await AndroidOutputSwitcher(android: true).call('7');
        expect(calls.last.method, 'switchTo');
        expect(calls.last.arguments, {'id': '7', 'strategy': wire});
      }
    });
  });

  group('outcome mapping', () {
    Future<OutputSwitchOutcome> answer(Object? reply) async {
      onSwitch = (_) => reply;
      return AndroidOutputSwitcher(android: true).call('3');
    }

    test('moved', () async {
      expect(
        await answer({'outcome': 'moved', 'via': 'mediaRouter2.transferTo'}),
        OutputSwitchOutcome.moved,
      );
    });

    test('the system switcher opened', () async {
      expect(
        await answer({'outcome': 'systemSwitcherOpened', 'via': 'panel'}),
        OutputSwitchOutcome.systemSwitcherOpened,
      );
    });

    test('failed, with or without a reason', () async {
      expect(
        await answer({'outcome': 'failed', 'reason': 'device_gone'}),
        OutputSwitchOutcome.failed,
      );
      expect(await answer({'outcome': 'surprise'}), OutputSwitchOutcome.failed);
      expect(await answer(null), OutputSwitchOutcome.failed);
    });

    test('a platform error is failed and never thrown', () async {
      onSwitch = (_) => throw PlatformException(code: 'boom');
      expect(
        await AndroidOutputSwitcher(android: true).call('3'),
        OutputSwitchOutcome.failed,
      );
    });

    test('anywhere but Android it is failed without a call', () async {
      expect(
        await AndroidOutputSwitcher(android: false).call('3'),
        OutputSwitchOutcome.failed,
      );
      expect(calls, isEmpty);
    });

    test('the port returns what the switcher answers', () async {
      onSwitch = (_) => {'outcome': 'systemSwitcherOpened', 'via': 'panel'};
      final port = AudioSessionLocalOutputPort(
        devices: () async => const [],
        switcher: AndroidOutputSwitcher(android: true).call,
      );
      expect(
        await port.switchTo('9'),
        OutputSwitchOutcome.systemSwitcherOpened,
      );
      await port.dispose();
    });
  });

  group('a deliberate switch is not a disconnect', () {
    test(
      'the guard is active during a switch and for the grace after',
      () async {
        var now = DateTime(2026);
        final guard = DeliberateSwitchGuard(now: () => now);
        expect(guard.active, isFalse);
        await guard.run(() async {
          expect(guard.active, isTrue);
        });
        expect(guard.active, isTrue);
        now = now.add(const Duration(seconds: 2));
        expect(guard.active, isTrue);
        now = now.add(const Duration(seconds: 2));
        expect(guard.active, isFalse);
      },
    );

    test('the guard ends when the switch throws', () async {
      final guard = DeliberateSwitchGuard(grace: Duration.zero);
      await expectLater(
        guard.run<void>(() async => throw StateError('x')),
        throwsStateError,
      );
      expect(guard.active, isFalse);
    });

    test('the switcher runs inside the guard', () async {
      final guard = DeliberateSwitchGuard();
      var activeDuringCall = false;
      onSwitch = (_) {
        activeDuringCall = guard.active;
        return {'outcome': 'moved', 'via': 'x'};
      };
      await AndroidOutputSwitcher(android: true, guard: guard).call('1');
      expect(activeDuringCall, isTrue);
    });

    test('the adapter drops becoming noisy during a switch only', () async {
      var now = DateTime(2026);
      final guard = DeliberateSwitchGuard(now: () => now);
      final adapter = AudioSessionAdapter(ios: false, switchGuard: guard);
      final events = <AudioSessionEvent>[];
      final subscription = adapter.events.listen(events.add);

      // A real unplug: nothing is switching, the engine must pause.
      adapter.onBecomingNoisy();
      await pumpEventQueue();
      expect(events, [isA<BecomingNoisy>()]);

      // The listener moves Bluetooth to the speaker: no pause.
      events.clear();
      await guard.run(() async {
        adapter.onBecomingNoisy();
      });
      adapter.onBecomingNoisy();
      await pumpEventQueue();
      expect(events, isEmpty);

      // After the grace a disconnect pauses again.
      now = now.add(const Duration(seconds: 10));
      adapter.onBecomingNoisy();
      await pumpEventQueue();
      expect(events, [isA<BecomingNoisy>()]);

      await subscription.cancel();
      await adapter.dispose();
    });
  });
}
