import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener presses the ear long
Future<void> theListenerPressesTheEarLong(WidgetTester tester) async {
  await listeningTab.pressEar(tester);
}
