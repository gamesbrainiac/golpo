import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the screen says that the offered plugin {'LibriVox'} could not be installed
Future<void> theScreenSaysThatTheOfferedPluginCouldNotBeInstalled(
  WidgetTester tester,
  String param1,
) async {
  expect(pluginScenario.plugins, isEmpty);
  expect(
    find.text('$param1 could not be installed. Nothing was changed.'),
    findsOneWidget,
  );
  expect(
    find.byKey(offeredProblemKey(pluginScenario.offeredId(param1))),
    findsOneWidget,
  );
}
