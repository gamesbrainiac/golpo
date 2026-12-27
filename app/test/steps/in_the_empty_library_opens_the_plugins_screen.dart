import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

/// Usage: {'Add a plugin'} in the empty library opens the Plugins screen
Future<void> inTheEmptyLibraryOpensThePluginsScreen(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(
    find.descendant(
      of: find.byKey(libraryEmptyStateKey),
      matching: find.text(param1),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(PluginListScreen), findsOneWidget);
}
