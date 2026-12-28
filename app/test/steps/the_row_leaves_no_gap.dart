import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the row leaves no gap
///
/// An omitted field leaves no empty line behind: every text of the row has
/// content, and the row holds the placeholder's initials, the title and the
/// second line only (a free book has no badge).
Future<void> theRowLeavesNoGap(WidgetTester tester) async {
  final texts = tester
      .widgetList<Text>(
        find.descendant(of: shownSearchRow, matching: find.byType(Text)),
      )
      .toList();
  expect(texts.every((t) => (t.data ?? '').trim().isNotEmpty), isTrue);
  expect(texts, hasLength(3));
}
