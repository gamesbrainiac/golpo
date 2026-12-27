import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user taps Install on the offered plugin {'LibriVox'}
Future<void> theUserTapsInstallOnTheOfferedPlugin(
  WidgetTester tester,
  String param1,
) async {
  await tapOfferedInstall(tester, param1);
}
