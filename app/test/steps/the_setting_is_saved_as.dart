import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the setting {'region'} is saved as {'uk'}
Future<void> theSettingIsSavedAs(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await expectSettingSaved(tester, param1, param2);
}
