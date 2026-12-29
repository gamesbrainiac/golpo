import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener pauses with the Text tab showing
Future<void> theListenerPausesWithTheTextTabShowing(WidgetTester tester) async {
  await listeningTab.pause(tester);
}
