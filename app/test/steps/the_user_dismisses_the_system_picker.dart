import 'package:flutter_test/flutter_test.dart';

import '../support/companion_card_harness.dart';

/// Usage: the user dismisses the system picker
Future<void> theUserDismissesTheSystemPicker(WidgetTester tester) async {
  cardScenario.picker.next = null;
  await tapAddFile(tester);
}
