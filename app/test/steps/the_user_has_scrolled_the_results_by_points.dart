import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Where each visible row of the results was drawn after the scroll.
Map<String, Offset> scrolledRowPositions = {};

/// Usage: the user has scrolled the results by {120} points
Future<void> theUserHasScrolledTheResultsByPoints(
  WidgetTester tester,
  num param1,
) async {
  await tester.drag(
    find.bySubtype<ListView>().first,
    Offset(0, -param1.toDouble()),
  );
  await settleSearch(tester);
  scrolledRowPositions = {
    for (final e in find.textContaining('Dracula part').evaluate())
      (e.widget as Text).data!: tester.getTopLeft(
        find.byElementPredicate((x) => x == e),
      ),
  };
  expect(scrolledRowPositions, isNotEmpty);
}
