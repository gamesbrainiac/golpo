import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: playback is unaffected
///
/// The audio backend has seen no command since the step that acted, and the
/// book is still sounding.
Future<void> playbackIsUnaffected(WidgetTester tester) async {
  final before = playerTextScenario.callsBefore;
  expect(before, isNotNull, reason: 'a step must note the calls first');
  expect(testPlayer.backend.calls, before);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
