import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener asks for {'Find my place'}
Future<void> theListenerAsksFor(WidgetTester tester, String param1) async {
  await listeningTab.tapText(tester, param1);
}
