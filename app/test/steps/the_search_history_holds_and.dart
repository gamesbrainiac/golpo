import 'package:flutter_test/flutter_test.dart';

import '../support/search_history_harness.dart';

/// Usage: the search history holds "dracula", "emma" and "ulysses"
/// Records the three queries in order, so the last one is the most recent.
Future<void> theSearchHistoryHoldsAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  await tester.runAsync(() => seedSearchHistory([param1, param2, param3]));
}
