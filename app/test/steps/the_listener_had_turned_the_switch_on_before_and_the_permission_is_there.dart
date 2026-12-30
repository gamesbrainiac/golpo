import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener had turned the switch on before, and the permission is there
Future<void> theListenerHadTurnedTheSwitchOnBeforeAndThePermissionIsThere(
  WidgetTester tester,
) async {
  await openListeningTab(tester, shown: false);
}
