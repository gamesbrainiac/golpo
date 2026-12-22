import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/read_text_action.dart';

/// Usage: a confirmation asks whether to switch the player to {'Dracula'}
Future<void> aConfirmationAsksWhetherToSwitchThePlayerTo(
  WidgetTester tester,
  String param1,
) async {
  await tester.pumpAndSettle();
  expect(find.byKey(readSwitchDialogKey), findsOneWidget);
  expect(find.text(readSwitchQuestion(param1)), findsOneWidget);
}
