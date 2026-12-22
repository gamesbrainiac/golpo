import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the search field contains {'Dracula Bram Stoker'}
Future<void> theSearchFieldContains(WidgetTester tester, String param1) async {
  final field = tester.widget<TextField>(find.byKey(linkTextFieldKey));
  expect(field.controller!.text, param1);
}
