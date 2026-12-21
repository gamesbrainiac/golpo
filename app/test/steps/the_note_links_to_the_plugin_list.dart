import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/search/search_results.dart';

/// Usage: the note links to the plugin list
Future<void> theNoteLinksToThePluginList(WidgetTester tester) async {
  await tester.tap(find.byKey(searchAddPluginNoteKey));
  await tester.pumpAndSettle();
  expect(find.byType(PluginListScreen), findsOneWidget);
}
