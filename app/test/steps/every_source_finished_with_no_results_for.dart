import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/search_harness.dart';

/// Usage: every source finished with no results for {'dracula'}
Future<void> everySourceFinishedWithNoResultsFor(
  WidgetTester tester,
  String param1,
) async {
  addSearchPlugin('Mock Store');
  searchScenario.port.handlers[sourceIdOf('Mock Store')] = (_) async =>
      const PluginSearchPageAnswer(PluginSearchPage(items: []));
  await openSearchTab(tester);
  await typeQuery(tester, param1);
}
