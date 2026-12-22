import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';

/// Usage: the user cancels the replace confirmation
Future<void> theUserCancelsTheReplaceConfirmation(WidgetTester tester) async {
  await tester.tap(find.byKey(companionReplaceCancelKey));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.byKey(companionReplaceDialogKey), findsNothing);
}
