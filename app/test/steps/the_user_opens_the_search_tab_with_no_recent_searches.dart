import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_recents.dart';

import '../support/search_harness.dart';

/// Usage: the user opens the Search tab with no recent searches
Future<void> theUserOpensTheSearchTabWithNoRecentSearches(
  WidgetTester tester,
) async {
  await openSearchTab(tester);
  expect(find.byKey(recentClearAllKey), findsNothing);
}
