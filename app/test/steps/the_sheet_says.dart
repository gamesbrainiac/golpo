import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_secret_row.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: the sheet says {'Enter a key or tap Cancel'}
Future<void> theSheetSays(WidgetTester tester, String param1) async {
  expect(find.byKey(secretSheetKey), findsOneWidget);
  expect(tester.widget<Text>(find.byKey(secretErrorKey)).data, param1);
}
