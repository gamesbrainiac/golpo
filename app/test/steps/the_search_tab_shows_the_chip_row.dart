import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab shows the chip row
Future<void> theSearchTabShowsTheChipRow(WidgetTester tester) async {
  // The library, a plugin with results and one that failed (its chip also
  // carries the problem mark).
  await testLibrary.addBook('Dracula', author: 'Bram Stoker');
  addSearchPlugin('Mock Store');
  addSearchPlugin('Fast Store');
  searchScenario.port.handlers[sourceIdOf('Fast Store')] = (_) async =>
      const PluginSearchRefusal(SourceStatus.failed);
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
  expect(find.byKey(searchChipRowKey), findsOneWidget);
}
