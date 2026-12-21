import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';

/// Usage: the sheet reads {'Use 1 credit for Dracula from Mock Store?'} with the buttons {'Confirm'} and {'Cancel'}
///
/// The host sheet is open with the question as text, and both buttons carry
/// the words.
Future<void> theSheetReadsWithTheButtonsAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  expect(find.byKey(spendSheetKey), findsOneWidget);
  expect(
    find.descendant(of: find.byKey(spendSheetKey), matching: find.text(param1)),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: find.byKey(spendConfirmKey),
      matching: find.text(param2),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: find.byKey(spendCancelKey),
      matching: find.text(param3),
    ),
    findsOneWidget,
  );
}
