import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/player_harness.dart';

/// Usage: an explanation is shown before the system prompt
Future<void> anExplanationIsShownBeforeTheSystemPrompt(
  WidgetTester tester,
) async {
  expect(find.byKey(playOnNearbyExplainKey), findsOneWidget);
  expect(find.text(playOnNearbyReason), findsOneWidget);
  expect(find.byKey(playOnNearbyAllowKey), findsOneWidget);
  expect(testPlayer.nearby.requests, 0);
}
