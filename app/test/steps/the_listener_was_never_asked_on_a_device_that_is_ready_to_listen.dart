import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener was never asked, on a device that is ready to listen
Future<void> theListenerWasNeverAskedOnADeviceThatIsReadyToListen(
  WidgetTester tester,
) async {
  await openListeningTab(tester, on: null, shown: false);
}
