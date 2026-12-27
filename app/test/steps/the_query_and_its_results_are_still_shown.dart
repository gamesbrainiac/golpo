import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the query {'dracula'} and its results are still shown
Future<void> theQueryAndItsResultsAreStillShown(
  WidgetTester tester,
  String query,
) async {
  expect(searchFieldText(tester), query);
  expect(searchRowFinder('Dracula 1'), findsOneWidget);
  expect(searchScenario.port.callsFor(query), hasLength(1));
}
