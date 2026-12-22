import 'package:flutter_test/flutter_test.dart';

import '../support/search_history_harness.dart';

/// Usage: the search history is empty
/// Reads the stored history (after the app restarted, so nothing is cached).
Future<void> theSearchHistoryIsEmpty(WidgetTester tester) async {
  final queries = await tester.runAsync(
    () async => (await searchHistoryStore()).list(),
  );
  expect(queries, isEmpty);
}
