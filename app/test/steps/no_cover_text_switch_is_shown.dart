import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_harness.dart';

/// Usage: no Cover / Text switch is shown
Future<void> noCoverTextSwitchIsShown(WidgetTester tester) async {
  expect(tabSwitch, findsNothing);
}
