import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin row of {'Flaky Search'} shows {'Paused after repeated errors'}
Future<void> thePluginRowOfShows(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(
    find.descendant(
      of: find.byKey(pluginStatusKey(pluginScenario.plugin(param1).id)),
      matching: find.text(param2),
    ),
    findsOneWidget,
  );
}
