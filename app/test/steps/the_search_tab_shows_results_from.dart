import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows {20} results from {'Mock Store'}
Future<void> theSearchTabShowsResultsFrom(
  WidgetTester tester,
  num param1,
  String param2,
) async {
  addSearchPlugin(param2);
  final id = sourceIdOf(param2);
  searchScenario.port.handlers[id] = (_) async => pageOf(param1.toInt(), id);
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}
