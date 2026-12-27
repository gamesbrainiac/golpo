import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: the user taps the report button of the plugin with the hostile name
Future<void> theUserTapsTheReportButtonOfThePluginWithTheHostileName(
  WidgetTester tester,
) async {
  await tapReport(tester, pluginScenario.plugins.single.name);
}
