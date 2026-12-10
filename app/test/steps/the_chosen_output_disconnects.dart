import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the chosen output disconnects
///
/// The Bluetooth output the player was showing goes away: the player is open
/// on it first, and the disconnect is the route change of the next step.
Future<void> theChosenOutputDisconnects(WidgetTester tester) async {
  testPlayer.routes.route = const OutputRoute(
    kind: OutputKind.bluetooth,
    name: 'Buds',
  );
  await ensurePlayerOpen(tester);
  await tester.pumpAndSettle();
  expect(
    find.descendant(
      of: find.byKey(playerOutputKey),
      matching: find.byIcon(outputKindIcon(OutputKind.bluetooth)),
    ),
    findsOneWidget,
  );
}
