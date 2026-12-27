import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: one recognition runs for the current position
Future<void> oneRecognitionRunsForTheCurrentPosition(
  WidgetTester tester,
) async {
  expectOneRecognitionHere();
}
