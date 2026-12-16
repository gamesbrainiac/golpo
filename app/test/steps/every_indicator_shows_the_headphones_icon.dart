import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/output_presentation.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_ui_harness.dart';

/// Usage: every indicator shows the headphones icon
///
/// The mini player's first, then (after opening it) the full-screen player's.
Future<void> everyIndicatorShowsTheHeadphonesIcon(WidgetTester tester) async {
  final headphones = find.byIcon(outputKindIcon(OutputKind.wiredHeadphones));
  expect(
    find.descendant(of: find.byKey(miniPlayerOutputKey), matching: headphones),
    findsOneWidget,
  );
  await ensurePlayerOpen(tester);
  await settlePlayer(tester);
  await tester.pumpAndSettle();
  expect(
    find.descendant(of: find.byKey(playerOutputKey), matching: headphones),
    findsOneWidget,
  );
}
