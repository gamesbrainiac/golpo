import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Usage: the row contains no link
///
/// No span has a tap recognizer, and the only tappable of the row is the row.
Future<void> theRowContainsNoLink(WidgetTester tester) async {
  final row = shownSearchRow;
  for (final paragraph in tester.widgetList<RichText>(
    find.descendant(of: row, matching: find.byType(RichText)),
  )) {
    paragraph.text.visitChildren((span) {
      expect(span is TextSpan && span.recognizer != null, isFalse);
      return true;
    });
  }
  // The row's own InkWell is its only tappable.
  expect(
    find.descendant(of: row, matching: find.byType(InkWell)),
    findsOneWidget,
  );
}
