import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_ui_harness.dart';

/// Usage: the speed picker is open
///
/// Opens the picker and chooses 1.5× in it, so the chosen speed differs from
/// the 1.0× default.
Future<void> theSpeedPickerIsOpen(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.tap(find.byKey(playerSpeedKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(speedPresetKey(PlaybackSpeed.of(1.5))));
  await settlePlayer(tester);
}
