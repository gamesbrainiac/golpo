@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late FakeCastClient client;
  late LeftoverSessionGuard guard;

  setUp(() {
    clock = FakeClock();
    client = FakeCastClient();
    guard = LeftoverSessionGuard(client: client, clock: clock);
    addTearDown(guard.dispose);
  });

  test(
    'without a leftover the phone may sound, and it is asked once',
    () async {
      await guard.start();
      await guard.start();
      expect(await guard.maySound(), isTrue);
      expect(guard.blocked, isFalse);
      expect(client.calls, ['endLeftover']);
    },
  );

  test('a play waits for the answer', () async {
    final gate = Completer<void>();
    client
      ..leftover = CastLeftover.ended
      ..leftoverGate = gate.future;
    unawaited(guard.start());
    bool? allowed;
    unawaited(guard.maySound().then((v) => allowed = v));
    await pumpEventQueue();
    expect(allowed, isNull);
    gate.complete();
    await pumpEventQueue();
    expect(allowed, isTrue);
  });

  test('a client that never answers refuses the first play once', () async {
    client.leftoverGate = Completer<void>().future;
    final changes = <bool>[];
    guard.changes.listen(changes.add);
    unawaited(guard.start());
    final first = guard.maySound();
    clock.advance(CastSessionLimits.commandTimeout);
    expect(await first, isFalse);
    expect(guard.blocked, isTrue);
    expect(await guard.maySound(), isTrue);
    expect(guard.blocked, isFalse);
    await pumpEventQueue();
    expect(changes, [true, false]);
  });
}
