import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener chooses Undo
Future<void> theListenerChoosesUndo(WidgetTester tester) async {
  await listeningTab.tapText(tester, 'Undo');
}
