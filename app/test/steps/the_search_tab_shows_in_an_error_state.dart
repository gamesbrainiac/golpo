import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows {'Mock Store'} in an error state
Future<void> theSearchTabShowsInAnErrorState(
  WidgetTester tester,
  String param1,
) async {
  addSearchPlugin(param1);
  searchScenario.port.handlers[sourceIdOf(param1)] = (_) async =>
      const PluginSearchRefusal(SourceStatus.failed);
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}
