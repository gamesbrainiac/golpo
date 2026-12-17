import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';

/// Usage: the picker is opened
Future<void> thePickerIsOpened(WidgetTester tester) async {
  await openPlayOnPicker(tester);
}
