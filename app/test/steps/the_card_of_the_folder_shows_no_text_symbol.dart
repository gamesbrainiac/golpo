import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';
import '../support/text_symbol_harness.dart';

/// Usage: the card of the folder {'Sci-fi'} shows no text symbol
Future<void> theCardOfTheFolderShowsNoTextSymbol(
  WidgetTester tester,
  String param1,
) async {
  await tester.pumpAndSettle();
  expect(folderRowFinder(param1), findsOneWidget);
  expect(textSymbolOfFolder(param1), findsNothing);
}
