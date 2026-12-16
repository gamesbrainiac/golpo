import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';

/// Usage: the user opens the picker
Future<void> theUserOpensThePicker(WidgetTester tester) async {
  await openPlayOnPicker(tester);
}
