import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener plays on
Future<void> theListenerPlaysOn(WidgetTester tester) async {
  listeningTab.follow.setPlaying(true);
  await listeningTab.untilMarked(tester);
}
