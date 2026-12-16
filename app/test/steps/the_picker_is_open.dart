import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';

/// Usage: the picker is open
Future<void> thePickerIsOpen(WidgetTester tester) async {
  await openPlayOnPicker(tester);
}
