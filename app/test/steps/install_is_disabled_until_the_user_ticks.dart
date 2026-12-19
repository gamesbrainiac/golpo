import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: Install is disabled until the user ticks {'I understand the risk'}
Future<void> installIsDisabledUntilTheUserTicks(
  WidgetTester tester,
  String param1,
) async {
  await installNeedsTick(tester, param1);
}
