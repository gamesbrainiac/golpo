import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener opens the Text tab with the switch on
Future<void> theListenerOpensTheTextTabWithTheSwitchOn(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  tab.follow.shownNotifier.value = true;
  await tab.settle(tester);
}
