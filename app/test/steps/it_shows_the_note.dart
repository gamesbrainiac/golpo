import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Usage: it shows the note {'Your query text is sent to the domains each included plugin declares.'}
Future<void> itShowsTheNote(WidgetTester tester, String param1) async {
  expect(tester.widget<Text>(find.byKey(searchPrivacyNoteKey)).data, param1);
}
