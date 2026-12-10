import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../support/player_ui_harness.dart';

/// Usage: it shows the Bluetooth icon with the accessible label {'Output: Buds, Bluetooth'}
Future<void> itShowsTheBluetoothIconWithTheAccessibleLabel(
  WidgetTester tester,
  String label,
) async {
  expect(
    find.descendant(
      of: find.byKey(playerOutputKey),
      matching: find.byIcon(outputKindIcon(OutputKind.bluetooth)),
    ),
    findsOneWidget,
  );
  expect(find.byIcon(Icons.smartphone), findsNothing);
  expect(nodeOf(tester, playerOutputKey).label, label);
}
