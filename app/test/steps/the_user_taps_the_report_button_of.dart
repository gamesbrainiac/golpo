import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the user taps the report button of {'Example Books'}
Future<void> theUserTapsTheReportButtonOf(
  WidgetTester tester,
  String param1,
) async {
  await tapReport(tester, param1);
}
