import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener changes from Cover to Text
Future<void> theListenerChangesFromCoverToText(WidgetTester tester) async {
  final tab = listeningTab;
  tab.follow.shownNotifier.value = true;
  await tab.settle(tester);
}
