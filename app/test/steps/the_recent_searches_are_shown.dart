import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_recents.dart';

/// Usage: the recent searches are shown
Future<void> theRecentSearchesAreShown(WidgetTester tester) async {
  expect(find.byKey(recentSearchKey('dracula')), findsOneWidget);
}
