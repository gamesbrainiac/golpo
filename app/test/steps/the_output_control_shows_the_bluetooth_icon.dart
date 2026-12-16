import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo_core/golpo_core.dart';

/// Usage: the Output control shows the Bluetooth icon
Future<void> theOutputControlShowsTheBluetoothIcon(WidgetTester tester) async {
  expect(
    find.descendant(
      of: find.byKey(playerOutputKey),
      matching: find.byIcon(outputKindIcon(OutputKind.bluetooth)),
    ),
    findsOneWidget,
  );
}
