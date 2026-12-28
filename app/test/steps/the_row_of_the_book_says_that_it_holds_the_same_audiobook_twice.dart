import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the row of the book says that it holds the same audiobook twice
Future<void> theRowOfTheBookSaysThatItHoldsTheSameAudiobookTwice(
  WidgetTester tester,
) async {
  expect(
    find.textContaining(RegExp('^2 copies · Frank Herbert')),
    findsOneWidget,
  );
  ensureScreenReader(tester);
  await tester.pumpAndSettle();
  expect(find.bySemanticsLabel(RegExp('Same audiobook twice')), findsWidgets);
  releaseScreenReader();
}
