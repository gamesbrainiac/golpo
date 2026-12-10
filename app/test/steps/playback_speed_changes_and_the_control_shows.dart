import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: playback speed changes and the control shows {1.75}×
Future<void> playbackSpeedChangesAndTheControlShows(
  WidgetTester tester,
  num speed,
) async {
  final engine = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  ).read(playbackEngineProvider).requireValue;
  final expected = PlaybackSpeed.of(speed.toDouble());
  expect(engine.state.speed, expected.value);
  // Close the sheet to see the control behind it.
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
  expect(
    find.descendant(
      of: find.byKey(playerSpeedKey),
      matching: find.text(expected.label),
    ),
    findsOneWidget,
  );
}
