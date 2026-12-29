import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: play is pressed on a headset
Future<void> playIsPressedOnAHeadset(WidgetTester tester) async {
  // The Text tab sees only that the book plays, wherever that was pressed:
  // nothing here is tapped.
  listeningTab.recogniser.answer = null;
  await listeningTab.play(tester);
}
