import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/text/read_text_action.dart';

import '../support/player_harness.dart';
import '../support/read_card_harness.dart';

/// Usage: nothing changes if the user cancels the confirmation
Future<void> nothingChangesIfTheUserCancelsTheConfirmation(
  WidgetTester tester,
) async {
  final loaded = readEngine(tester).state.bookId;
  final calls = List.of(testPlayer.backend.calls);
  await tester.tap(find.byKey(readSwitchCancelKey));
  await tester.pumpAndSettle();
  expect(find.byKey(readSwitchDialogKey), findsNothing);
  expect(find.byType(FullScreenPlayer), findsNothing);
  expect(readEngine(tester).state.bookId, loaded);
  expect(readEngine(tester).state.bookId, readScenario.playing!.id);
  expect(testPlayer.backend.calls, calls);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
