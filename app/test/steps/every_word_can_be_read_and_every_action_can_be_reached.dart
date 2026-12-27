import 'package:flutter_test/flutter_test.dart';

import '../support/listening_large_text.dart';

/// Usage: every word can be read and every action can be reached
Future<void> everyWordCanBeReadAndEveryActionCanBeReached(
  WidgetTester tester,
) async {
  final check = largeTextCheck;
  expect(check.shown, hasLength(22));
  expect(check.problems, isEmpty);
}
