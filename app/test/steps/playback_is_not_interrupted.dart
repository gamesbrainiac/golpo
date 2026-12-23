import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: playback is not interrupted
///
/// The audio backend has seen no command since the step that noted its calls
/// and the book is still sounding.
Future<void> playbackIsNotInterrupted(WidgetTester tester) async {
  final before = playerTextScenario.callsBefore;
  expect(before, isNotNull, reason: 'a step must note the calls first');
  expect(testPlayer.backend.calls, before);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
