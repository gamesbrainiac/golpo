import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/edit/edit_item_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the title field shows an error
Future<void> theTitleFieldShowsAnError(WidgetTester tester) async {
  final field = tester.widget<TextField>(find.byKey(editTitleKey));
  expect(field.decoration?.errorText, isNotNull);
  expect(find.text('Enter a title.'), findsOneWidget);
}
