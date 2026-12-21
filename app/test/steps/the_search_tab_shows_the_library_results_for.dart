import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows the library results for {'dracula'}
///
/// The library has enough matching books to scroll; Mock Store, a search
/// plugin of the scenario, has not answered yet.
Future<void> theSearchTabShowsTheLibraryResultsFor(
  WidgetTester tester,
  String param1,
) async {
  await seedDraculaBooks(12);
  addSearchPlugin('Mock Store');
  searchScenario.hold(sourceIdOf('Mock Store'));
  await openSearchTab(tester);
  await typeQuery(tester, param1);
}
