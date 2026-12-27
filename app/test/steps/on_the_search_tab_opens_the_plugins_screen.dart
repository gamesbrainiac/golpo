import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

/// Usage: {'Add a plugin'} on the Search tab opens the Plugins screen
Future<void> onTheSearchTabOpensThePluginsScreen(
  WidgetTester tester,
  String param1,
) async {
  await tester.tap(find.text(param1));
  await tester.pumpAndSettle();
  expect(find.byType(PluginListScreen), findsOneWidget);
}
