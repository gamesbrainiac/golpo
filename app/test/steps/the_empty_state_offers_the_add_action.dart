import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the empty state offers the add action
Future<void> theEmptyStateOffersTheAddAction(WidgetTester tester) async {
  expect(
    find.descendant(
      of: find.byKey(libraryEmptyStateKey),
      matching: find.widgetWithText(FilledButton, 'Import audiobooks'),
    ),
    findsOneWidget,
  );
}
