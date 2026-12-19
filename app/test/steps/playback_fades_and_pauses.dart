import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: playback fades and pauses
///
/// The volume went down in steps to silence, playback is paused and the
/// volume is back to normal for the next play.
Future<void> playbackFadesAndPauses(WidgetTester tester) async {
  final volumes = [
    for (final c in testPlayer.backend.callsNamed('setVolume'))
      c.args.single! as double,
  ];
  expect(volumes.length, greaterThan(2), reason: 'the volume was ramped');
  expect(volumes.contains(0.0), isTrue, reason: 'it reached silence');
  expect(appEngine(tester).state.status, PlaybackStatus.paused);
  expect(testPlayer.backend.volume, greaterThan(0));
  expect(testPlayer.backend.volume, volumes.first > 1 ? volumes.first : 1.0);
}
