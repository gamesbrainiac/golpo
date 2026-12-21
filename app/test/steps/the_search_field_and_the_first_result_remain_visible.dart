import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:golpo/features/search/search_screen.dart';

import '../support/search_a11y_harness.dart';

/// Usage: the search field and the first result remain visible
Future<void> theSearchFieldAndTheFirstResultRemainVisible(
  WidgetTester tester,
) async {
  final top =
      tester.view.physicalSize.height / tester.view.devicePixelRatio -
      testKeyboardHeight;
  expect(tester.takeException(), isNull);
  // The field is whole above the keyboard.
  final field = tester.getRect(find.byKey(searchFieldKey));
  expect(field.top, greaterThanOrEqualTo(0));
  expect(field.bottom, lessThanOrEqualTo(top), reason: 'field above keyboard');
  // The first result shows at least a tap target's worth of its top (the
  // rest scrolls into view; at 200% on this phone a whole row is taller than
  // the room that is left).
  final row = tester.getRect(find.byType(SearchResultRow).first);
  expect(row.top + 44, lessThanOrEqualTo(top), reason: 'first result visible');
}
