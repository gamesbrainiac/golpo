import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the account plugin {'Mock Store'} has last known account values
Future<void> theAccountPluginHasLastKnownAccountValues(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.plugin(param1).account = signedInSnapshot(
    'Ada',
    120,
    7,
    lastKnownAge,
  );
}
