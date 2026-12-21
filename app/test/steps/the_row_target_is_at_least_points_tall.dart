import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the row target is at least {44} points tall
Future<void> theRowTargetIsAtLeastPointsTall(
  WidgetTester tester,
  num param1,
) async {
  expect(tester.getSize(shownSearchRow).height, greaterThanOrEqualTo(param1));
}
