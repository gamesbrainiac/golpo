import 'package:flutter_test/flutter_test.dart';

import '../support/hostile_book_harness.dart';

/// Usage: network monitoring is on
Future<void> networkMonitoringIsOn(WidgetTester tester) async {
  final recorder = NetworkRecorder()..install();
  addTearDown(recorder.uninstall);
  securityScenario.recorder = recorder;
}
