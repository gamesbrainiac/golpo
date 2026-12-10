import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_ui_harness.dart';

/// Usage: the control shows the icon of the new active route
Future<void> theControlShowsTheIconOfTheNewActiveRoute(
  WidgetTester tester,
) async {
  Finder icon(OutputKind kind) => find.descendant(
    of: find.byKey(playerOutputKey),
    matching: find.byIcon(outputKindIcon(kind)),
  );
  expect(icon(OutputKind.phoneSpeaker), findsOneWidget);
  expect(icon(OutputKind.bluetooth), findsNothing);
  expect(nodeOf(tester, playerOutputKey).label, 'Output: Phone');
}
