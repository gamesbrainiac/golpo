import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is off and the Text tab is showing
Future<void> theSwitchIsOffAndTheTextTabIsShowing(WidgetTester tester) async {
  await openListeningTab(tester, on: false);
}
