import 'package:flutter_test/flutter_test.dart';

import '../support/replace_unlink_harness.dart';

/// Usage: the Text switch is hidden
Future<void> theTextSwitchIsHidden(WidgetTester tester) async {
  expect(playerTabRig().switchVisible, isFalse);
}
