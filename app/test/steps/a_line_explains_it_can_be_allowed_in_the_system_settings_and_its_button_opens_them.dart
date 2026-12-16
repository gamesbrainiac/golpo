import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/player_harness.dart';

/// Usage: a line explains it can be allowed in the system settings and its button opens them
Future<void>
aLineExplainsItCanBeAllowedInTheSystemSettingsAndItsButtonOpensThem(
  WidgetTester tester,
) async {
  expect(find.byKey(playOnNearbyExplainKey), findsNothing);
  expect(find.textContaining('system settings'), findsOneWidget);
  expect(testPlayer.nearby.settingsOpened, 0);
  await tester.tap(find.text('Open settings'));
  await tester.pumpAndSettle();
  expect(testPlayer.nearby.settingsOpened, 1);
  expect(testPlayer.nearby.requests, 0);
}
