import 'package:flutter_test/flutter_test.dart';

import '../support/text_symbol_harness.dart';

/// Usage: the card of {'Dracula'} shows the text symbol at the top end corner of its cover
Future<void> theCardOfShowsTheTextSymbolAtTheTopEndCornerOfItsCover(
  WidgetTester tester,
  String param1,
) async {
  await tester.pumpAndSettle();
  expect(textSymbolOf(param1), findsOneWidget);
  expectTextSymbolPlace(tester, param1);
}
