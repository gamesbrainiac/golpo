// The host's run of the simulator journey "ios-linked-playback" (LIB-231,
// integration_test/ios_linked_playback_test.dart) against stand-ins for the
// Swift side and for the player, so a mistake in the journey or in the Dart
// half fails in the gate. What the Swift side does is checked by `make
// test-ios-rules` and by `make e2e-ios`.
@Tags(['library-import'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../integration_test/ios_linked_playback_test.dart' as journey;
import '../support/fake_ios_documents.dart';
import 'audio/fake_player_port.dart';

/// The time of the test binding, which moves with each pumped frame.
final class _TestTime implements Clock {
  const _TestTime(this._tester);

  final WidgetTester _tester;

  @override
  DateTime now() => _tester.binding.clock.now();

  @override
  Timer schedule(Duration delay, void Function() callback) =>
      Timer(delay, callback);

  @override
  Timer scheduleRepeating(Duration period, void Function() callback) =>
      Timer.periodic(period, (_) => callback());
}

void main() {
  final platform = FakeIosDocuments();
  setUp(platform.install);
  tearDown(() {
    platform.uninstall();
    expect(platform.openFiles, 0, reason: 'every opened file was closed');
    expect(platform.heldLists, 0, reason: 'the player gave everything back');
  });
  journey.main(
    hostClock: _TestTime.new,
    hostPlayer: (tester) => FakePlayerPort(
      _TestTime(tester),
      defaultDuration: const Duration(seconds: 6),
      supportsBoost: false,
      // As on iOS: a path opens only while access to it is held.
      canOpen: (path) => platform.heldLists > 0 && File(path).existsSync(),
    ),
  );
}
