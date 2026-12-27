import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/log/log_options.dart';

import '../support/plugin_log_harness.dart';

/// Usage: the user exports the activity log
Future<void> theUserExportsTheActivityLog(WidgetTester tester) async {
  await pumpPluginLog(tester, scenarioLog, exporter: scenarioLogExporter);
  await tapLogOption(tester, logExportKey);
}
