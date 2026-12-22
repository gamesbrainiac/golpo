import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/player_text_harness.dart';

/// Usage: the same book's player is reopened
Future<void> theSameBooksPlayerIsReopened(WidgetTester tester) async {
  await tester.tap(find.byKey(miniPlayerOpenKey));
  await tester.pumpAndSettle();
  await settleText(tester);
}
