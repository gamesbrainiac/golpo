import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no recognition runs
Future<void> noRecognitionRuns(WidgetTester tester) async {
  expect(listeningTab.recogniser.requests, isEmpty);
}
