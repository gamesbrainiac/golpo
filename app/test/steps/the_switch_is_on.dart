import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the switch is on
Future<void> theSwitchIsOn(WidgetTester tester) async {
  await openListeningTab(tester, shown: false);
}
