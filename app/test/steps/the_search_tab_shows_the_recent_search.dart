import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/library_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab shows the recent search {'dracula'}
Future<void> theSearchTabShowsTheRecentSearch(
  WidgetTester tester,
  String param1,
) async {
  addSearchPlugin('Mock Store');
  final db = testLibrary.db;
  await testLibrary.ready;
  await DriftSearchHistoryStore(
    db,
    settings: DriftSettingsStore(db),
    clock: searchScenario.clock,
  ).record(param1);
  await openSearchTab(tester);
}
