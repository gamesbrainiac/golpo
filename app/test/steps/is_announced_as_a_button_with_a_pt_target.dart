import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: {'Remove Mock Store'} is announced as a button with a {44} pt target
Future<void> isAnnouncedAsAButtonWithAPtTarget(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  await expectDetailButtonAnnounced(tester, param1, param2);
}
