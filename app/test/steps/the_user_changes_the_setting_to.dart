import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user changes the setting {'region'} to {'uk'}
Future<void> theUserChangesTheSettingTo(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await changeSetting(tester, param1, param2);
}
