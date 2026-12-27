import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener chooses {'Find my place'}
Future<void> theListenerChooses(WidgetTester tester, String param1) async {
  final tab =
      listeningTabOrNull ??
      (param1 == 'Not now'
          ? await openChapterSuggestion(tester)
          : await openListeningTab(tester));
  await tab.tapText(tester, param1);
}
