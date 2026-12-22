import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_text_harness.dart';

/// Usage: the audio keeps playing
///
/// The book still sounds, and (when a step noted the calls first) the audio
/// backend has seen no command since.
Future<void> theAudioKeepsPlaying(WidgetTester tester) async {
  expect(testPlayer.backend.status.isSounding, isTrue);
  final before = playerTextScenario.callsBefore;
  if (before != null) expect(testPlayer.backend.calls, before);
}
