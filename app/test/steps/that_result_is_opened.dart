import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: that result is opened
Future<void> thatResultIsOpened(WidgetTester tester) async {
  expect(searchScenario.opened.map((r) => r.title), ['Dracula 0']);
}
