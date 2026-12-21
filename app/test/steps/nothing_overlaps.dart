import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_a11y_harness.dart';
import '../support/search_harness.dart';

/// Usage: nothing overlaps
Future<void> nothingOverlaps(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  // The texts of the row; the placeholder cover has its own text inside.
  final texts = find.descendant(
    of: shownSearchRow,
    matching: find.byType(Text),
  );
  final cover = find.descendant(
    of: shownSearchRow,
    matching: find.byKey(
      searchResultCoverKey(sourceIdOf('Mock Store'), 'item-1'),
    ),
  );
  expectNoOverlap([
    tester.getRect(cover),
    for (final e in texts.evaluate())
      if (find
          .ancestor(of: find.byElementPredicate((x) => x == e), matching: cover)
          .evaluate()
          .isEmpty)
        tester.getRect(find.byElementPredicate((x) => x == e)),
  ], 'row parts');
}
