import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/text_symbol_harness.dart';

/// Usage: the card of {'Dune'} shows no text symbol
Future<void> theCardOfShowsNoTextSymbol(
  WidgetTester tester,
  String param1,
) async {
  await tester.pumpAndSettle();
  expect(bookRowFinder(param1), findsOneWidget);
  expect(textSymbolOf(param1), findsNothing);
}
