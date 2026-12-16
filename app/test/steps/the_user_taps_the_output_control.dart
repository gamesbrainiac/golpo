import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';

/// Usage: the user taps the Output control
Future<void> theUserTapsTheOutputControl(WidgetTester tester) async {
  await openPlayOnPicker(tester);
}
