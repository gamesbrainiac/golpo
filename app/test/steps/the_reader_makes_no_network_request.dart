import 'package:flutter_test/flutter_test.dart';

import '../support/hostile_book_harness.dart';

/// Usage: the reader makes no network request
Future<void> theReaderMakesNoNetworkRequest(WidgetTester tester) async {
  final scenario = securityScenario;
  // The book was really read: every chapter was loaded and drawn.
  expect(scenario.chaptersRead, scenario.chapterCount);
  expect(scenario.chapterCount, greaterThan(0));
  expect(scenario.recorder!.attempts, isEmpty);
}
