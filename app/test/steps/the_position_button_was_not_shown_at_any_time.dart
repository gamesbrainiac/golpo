import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the position button was not shown at any time
Future<void> thePositionButtonWasNotShownAtAnyTime(WidgetTester tester) async {
  expect(listeningTab.positionButton, [false]);
}
