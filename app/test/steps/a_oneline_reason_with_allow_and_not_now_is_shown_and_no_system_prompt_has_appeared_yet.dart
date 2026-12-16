import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/player_harness.dart';

/// Usage: a oneline reason with Allow and Not now is shown and no system prompt has appeared yet
Future<void>
aOnelineReasonWithAllowAndNotNowIsShownAndNoSystemPromptHasAppearedYet(
  WidgetTester tester,
) async {
  expect(find.text(playOnNearbyReason), findsOneWidget);
  expect(find.byKey(playOnNearbyAllowKey), findsOneWidget);
  expect(find.byKey(playOnNearbyNotNowKey), findsOneWidget);
  expect(testPlayer.nearby.requests, 0);
}
