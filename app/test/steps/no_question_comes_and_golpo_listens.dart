import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no question comes, and Golpo listens
Future<void> noQuestionComesAndGolpoListens(WidgetTester tester) async {
  expect(listeningTab.seen, isEmpty);
  expect(listeningTab.recogniser.prepared, isEmpty);
  expectOneRecognitionHere();
}
