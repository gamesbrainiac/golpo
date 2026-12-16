import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the user taps Allow, accepts the system prompt and taps {'This phone'}
Future<void> theUserTapsAllowAcceptsTheSystemPromptAndTaps(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(find.byKey(playOnNearbyAllowKey));
  await tester.pumpAndSettle();
  expect(testPlayer.nearby.requests, 1);
  await tester.tap(rowNamed(param1));
  await tester.pumpAndSettle();
}
