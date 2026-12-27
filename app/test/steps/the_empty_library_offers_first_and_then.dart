import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the empty library offers {'Import audiobooks'} first and then {'Add a plugin'}
Future<void> theEmptyLibraryOffersFirstAndThen(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final empty = find.byKey(libraryEmptyStateKey);
  final buttons = find.descendant(
    of: empty,
    matching: find.bySubtype<ButtonStyleButton>(),
  );
  expect(buttons, findsNWidgets(2));
  final first = find.widgetWithText(FilledButton, param1);
  final second = find.widgetWithText(OutlinedButton, param2);
  expect(
    tester.getTopLeft(second).dy,
    greaterThanOrEqualTo(tester.getBottomLeft(first).dy),
  );
}
