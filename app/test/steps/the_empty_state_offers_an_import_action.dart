import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the empty state offers an import action
Future<void> theEmptyStateOffersAnImportAction(WidgetTester tester) async {
  expect(
    find.descendant(
      of: find.byKey(const ValueKey('library-empty-state')),
      matching: find.widgetWithText(FilledButton, 'Import audiobooks'),
    ),
    findsOneWidget,
  );
}
