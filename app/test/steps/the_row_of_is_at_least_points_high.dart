import 'package:flutter_test/flutter_test.dart';

import '../support/library_checks.dart';

/// Usage: the row of {'Dune'} is at least {44} points high
Future<void> theRowOfIsAtLeastPointsHigh(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  expect(
    tester.getSize(bookRowFinder(param1)).height,
    greaterThanOrEqualTo(param2),
  );
}
