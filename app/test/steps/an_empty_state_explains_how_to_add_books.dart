import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';

/// Usage: an empty state explains how to add books
Future<void> anEmptyStateExplainsHowToAddBooks(WidgetTester tester) async {
  expect(
    find.descendant(
      of: find.byKey(libraryEmptyStateKey),
      matching: find.textContaining('Add audiobooks'),
    ),
    findsOneWidget,
  );
}
