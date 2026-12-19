import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the detail screen of {'Mock Store'} is opened
Future<void> theDetailScreenOfIsOpened(
  WidgetTester tester,
  String param1,
) async {
  await openPluginScreen(tester, detailLocationOf(param1));
}
