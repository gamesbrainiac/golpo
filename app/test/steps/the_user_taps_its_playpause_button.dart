import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user taps its play/pause button
Future<void> theUserTapsItsPlaypauseButton(WidgetTester tester) async {
  await tester.tap(find.byKey(miniPlayerPlayPauseKey));
  await settlePlayer(tester);
}
