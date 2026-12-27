import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is on and Cover is showing
Future<void> theSwitchIsOnAndCoverIsShowing(WidgetTester tester) async {
  await openListeningTab(tester, shown: false);
}
