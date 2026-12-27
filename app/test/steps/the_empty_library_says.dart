import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';

/// Usage: the empty library says {'Add audiobooks from your device, or add a plugin to find books online.'}
Future<void> theEmptyLibrarySays(WidgetTester tester, String param1) async {
  expect(
    find.descendant(
      of: find.byKey(libraryEmptyStateKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
}
