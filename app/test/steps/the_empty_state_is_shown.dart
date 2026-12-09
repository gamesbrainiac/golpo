import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the {'Library'} empty state is shown
///
/// Empty states carry the key `<tab in lower case>-empty-state`.
Future<void> theEmptyStateIsShown(WidgetTester tester, String tab) async {
  expect(
    find.byKey(ValueKey('${tab.toLowerCase()}-empty-state')),
    findsOneWidget,
  );
}
