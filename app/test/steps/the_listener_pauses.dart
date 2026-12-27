import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener pauses
Future<void> theListenerPauses(WidgetTester tester) async {
  await listeningTab.pause(tester);
}
