import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_filter_button.dart';

/// Usage: a message says no books match
Future<void> aMessageSaysNoBooksMatch(WidgetTester tester) async {
  expect(find.byKey(libraryFilterNoMatchesKey), findsOneWidget);
  expect(find.text('No books match'), findsOneWidget);
}
