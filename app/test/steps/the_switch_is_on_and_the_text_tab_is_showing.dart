import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is on and the Text tab is showing
Future<void> theSwitchIsOnAndTheTextTabIsShowing(WidgetTester tester) async {
  await openListeningTab(tester);
}
