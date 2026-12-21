import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows {'Mock Store'} finished with no results
///
/// Another plugin has results, so the screen shows the sections and not the
/// "no results anywhere" state.
Future<void> theSearchTabShowsFinishedWithNoResults(
  WidgetTester tester,
  String param1,
) async {
  addSearchPlugin(param1);
  searchScenario.port.handlers[sourceIdOf(param1)] = (_) async =>
      const PluginSearchPageAnswer(PluginSearchPage(items: []));
  addSearchPlugin('Other Store');
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}
