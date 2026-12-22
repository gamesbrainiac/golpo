import 'package:flutter_test/flutter_test.dart';

/// Usage: the empty state explains how to find books in Search
Future<void> theEmptyStateExplainsHowToFindBooksInSearch(
  WidgetTester tester,
) async {
  expect(find.text('No downloads yet'), findsOneWidget);
  expect(find.textContaining('Search'), findsWidgets);
  expect(find.textContaining('Find a book in Search'), findsOneWidget);
}
