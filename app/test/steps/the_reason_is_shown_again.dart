import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the reason is shown again
Future<void> theReasonIsShownAgain(WidgetTester tester) async {
  expect(listeningTab.message(tester), placeNotSureLabel);
}
