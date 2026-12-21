import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

import '../support/search_harness.dart';

/// Usage: the search field holds {'dracula'} with a search in flight
///
/// The query was submitted (so it is a recent search) and the plugin has not
/// answered: its call is pending.
Future<void> theSearchFieldHoldsWithASearchInFlight(
  WidgetTester tester,
  String param1,
) async {
  addSearchPlugin('Mock Store');
  searchScenario.hold(sourceIdOf('Mock Store'));
  await openSearchTab(tester);
  await tester.enterText(find.byKey(searchFieldKey), param1);
  await submitQuery(tester);
  expect(searchScenario.port.calls, hasLength(1));
  expect(searchScenario.port.calls.single.cancel.isCancelled, isFalse);
}
