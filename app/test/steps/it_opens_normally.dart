import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: it opens normally
Future<void> itOpensNormally(WidgetTester tester) async {
  final f = followScenario;
  expect(f.controller.location!.chapterIndex, unmatchedTextChapter);
  expect(f.title(tester), 'Title $unmatchedTextChapter');
  expect(tester.takeException(), isNull);
}
