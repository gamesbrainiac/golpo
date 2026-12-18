import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_search_results.dart';

/// Usage: a no-results message is shown
Future<void> aNoresultsMessageIsShown(WidgetTester tester) async {
  expect(find.byKey(librarySearchNoResultsKey), findsOneWidget);
  expect(find.text('No results'), findsOneWidget);
}
