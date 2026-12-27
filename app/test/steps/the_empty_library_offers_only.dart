import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the empty library offers only {'Import audiobooks'}
Future<void> theEmptyLibraryOffersOnly(
  WidgetTester tester,
  String param1,
) async {
  final buttons = find.descendant(
    of: find.byKey(libraryEmptyStateKey),
    matching: find.bySubtype<ButtonStyleButton>(),
  );
  expect(buttons, findsOneWidget);
  expect(
    find.descendant(of: buttons, matching: find.text(param1)),
    findsOneWidget,
  );
}
