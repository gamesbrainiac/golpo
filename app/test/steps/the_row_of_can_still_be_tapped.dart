import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the row of {'Dracula'} can still be tapped
Future<void> theRowOfCanStillBeTapped(
  WidgetTester tester,
  String param1,
) async {
  final before = searchScenario.opened.length;
  await tester.tap(searchRowFinder(param1));
  await tester.pump();
  expect(searchScenario.opened, hasLength(before + 1));
  expect(searchScenario.opened.last.title, param1);
}
