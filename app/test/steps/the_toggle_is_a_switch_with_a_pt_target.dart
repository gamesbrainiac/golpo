import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the toggle is a switch with a {44} pt target
Future<void> theToggleIsASwitchWithAPtTarget(
  WidgetTester tester,
  num param1,
) async {
  await expectToggleIsSwitch(tester, param1);
}
