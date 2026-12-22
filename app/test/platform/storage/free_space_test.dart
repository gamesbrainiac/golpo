// The free-space channel adapter against a mocked channel (task 3.39). What
// StatFs and the iOS volume keys answer is only observable on a device.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo_core/golpo_core.dart';

const _channel = MethodChannel(ChannelFreeSpaceProbe.channelName);

final class _Clock implements Clock {
  DateTime at = DateTime.utc(2026, 12, 22);

  @override
  DateTime now() => at;

  @override
  Timer schedule(Duration delay, void Function() callback) =>
      throw UnsupportedError('unused');

  @override
  Timer scheduleRepeating(Duration period, void Function() callback) =>
      throw UnsupportedError('unused');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  late Future<Object?> Function(MethodCall) answer;
  late _Clock clock;

  setUp(() {
    calls.clear();
    clock = _Clock();
    answer = (_) async => 1000;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          calls.add(call);
          return answer(call);
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  ChannelFreeSpaceProbe probe({Duration? timeout}) => ChannelFreeSpaceProbe(
    clock: clock,
    timeout: timeout ?? const Duration(seconds: 5),
  );

  test('a value is returned and the path is sent', () async {
    answer = (_) async => 123456789012;
    expect(await probe().freeBytes('/data/root'), 123456789012);
    expect(calls.single.method, 'freeBytes');
    expect(calls.single.arguments, {'path': '/data/root'});
  });

  test('a channel error is unknown, never thrown', () async {
    answer = (_) async => throw PlatformException(code: 'outside');
    expect(await probe().freeBytes('/x'), isNull);
  });

  test('a missing handler is unknown', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
    expect(await probe().freeBytes('/x'), isNull);
  });

  test('a platform that never answers is unknown after the timeout', () async {
    answer = (_) => Completer<Object?>().future;
    expect(
      await probe(timeout: const Duration(milliseconds: 20)).freeBytes('/x'),
      isNull,
    );
  });

  test('answers are cached for a short time, per path', () async {
    final p = probe();
    expect(await p.freeBytes('/a'), 1000);
    answer = (_) async => 2000;
    clock.at = clock.at.add(const Duration(seconds: 4));
    expect(await p.freeBytes('/a'), 1000, reason: 'still cached');
    expect(await p.freeBytes('/b'), 2000, reason: 'another path');
    clock.at = clock.at.add(const Duration(seconds: 2));
    expect(await p.freeBytes('/a'), 2000, reason: 'expired');
    expect(calls, hasLength(3));
  });

  test('invalidate forgets the cache and announces a change', () async {
    final p = probe();
    var changes = 0;
    p.changes.listen((_) => changes++);
    expect(await p.freeBytes('/a'), 1000);
    answer = (_) async => 3000;
    p.invalidate();
    expect(await p.freeBytes('/a'), 3000);
    await Future<void>.delayed(Duration.zero);
    expect(changes, 1);
  });

  test('negative and absurd values are unknown', () async {
    for (final bad in <Object?>[-1, 1 << 51, null, 'lots']) {
      answer = (_) async => bad;
      clock.at = clock.at.add(const Duration(minutes: 1));
      expect(await probe().freeBytes('/x'), isNull, reason: '$bad');
    }
  });

  test('zero is a real answer', () async {
    answer = (_) async => 0;
    expect(await probe().freeBytes('/x'), 0);
  });
}
