import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/search_harness.dart';

/// Usage: the Search tab shows {'Mock Store'} rejected with {'auth-required'}
Future<void> theSearchTabShowsRejectedWith(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  addSearchPlugin(param1);
  final status = switch (param2) {
    'auth-required' => SourceStatus.needsSignIn,
    'rate-limited' => SourceStatus.rateLimited,
    'plugin-fault' => SourceStatus.failed,
    _ => throw UnimplementedError('rejected with "$param2"'),
  };
  searchScenario.port.handlers[sourceIdOf(param1)] = (_) async =>
      PluginSearchRefusal(status);
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}
