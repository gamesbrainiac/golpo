import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the user taps Not now and opens the picker again later
Future<void> theUserTapsNotNowAndOpensThePickerAgainLater(
  WidgetTester tester,
) async {
  await tester.tap(find.byKey(playOnNearbyNotNowKey));
  await tester.pumpAndSettle();
  expect(testPlayer.nearby.requests, 0);
  Navigator.of(tester.element(find.byType(PlayOnSheet))).pop();
  await tester.pumpAndSettle();
  expect(find.text('Play on'), findsNothing);
  await openPlayOnPicker(tester);
}
