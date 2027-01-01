import 'package:flutter_test/flutter_test.dart';

import '../support/text_symbol_harness.dart';

/// Usage: the text symbol is {32} points wide and high, {8} points from the top and end edges of the cover
Future<void>
theTextSymbolIsPointsWideAndHighPointsFromTheTopAndEndEdgesOfTheCover(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  await tester.pumpAndSettle();
  expectTextSymbolPlace(
    tester,
    'Dracula',
    size: param1.toDouble(),
    inset: param2.toDouble(),
  );
}
