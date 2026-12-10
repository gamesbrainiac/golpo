import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user taps the chapter button
Future<void> theUserTapsTheChapterButton(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.tap(find.byKey(playerChapterButtonKey));
  await tester.pumpAndSettle();
}
