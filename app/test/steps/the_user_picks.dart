import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/speed_sheet.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user picks {1.75}×
Future<void> theUserPicks(WidgetTester tester, num speed) async {
  await ensurePlayerOpen(tester);
  await tester.tap(find.byKey(playerSpeedKey));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(speedPresetKey(PlaybackSpeed.of(speed.toDouble()))),
  );
  await settlePlayer(tester);
}
