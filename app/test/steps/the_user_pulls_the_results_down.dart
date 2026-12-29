import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Usage: the user pulls the results down
Future<void> theUserPullsTheResultsDown(WidgetTester tester) async {
  await tester.fling(
    find.bySubtype<ListView>().first,
    const Offset(0, 300),
    1000,
  );
  await settleSearch(tester);
}
