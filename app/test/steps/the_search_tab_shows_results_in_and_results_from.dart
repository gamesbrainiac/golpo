import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/search_harness.dart';

/// Usage: the Search tab shows {2} results in {'In your library'} and {20} results from {'Mock Store'}
Future<void> theSearchTabShowsResultsInAndResultsFrom(
  WidgetTester tester,
  num param1,
  String param2,
  num param3,
  String param4,
) async {
  for (var i = 0; i < param1; i++) {
    await testLibrary.addBook('Dracula part $i');
  }
  addSearchPlugin(param4);
  final id = sourceIdOf(param4);
  searchScenario.port.handlers[id] = (_) async => pageOf(param3.toInt(), id);
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}
