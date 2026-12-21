import 'package:flutter_test/flutter_test.dart';

import '../support/search_a11y_harness.dart';
import '../support/search_harness.dart';

/// Usage: the title wraps up to {3} lines
Future<void> theTitleWrapsUpToLines(WidgetTester tester, num param1) async {
  final title = find.descendant(
    of: shownSearchRow,
    matching: find.textContaining('The Complete Annotated'),
  );
  final lines = linesOf(tester, title);
  expect(lines, greaterThan(1), reason: 'the title wraps');
  expect(lines, lessThanOrEqualTo(param1));
}
