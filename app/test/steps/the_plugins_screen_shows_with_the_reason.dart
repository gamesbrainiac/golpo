import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

/// Usage: the Plugins screen shows {'Plugins could not start'} with the reason {'Built-in plugins are not signed for release'}
Future<void> thePluginsScreenShowsWithTheReason(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(find.byKey(pluginListErrorKey), findsOneWidget);
  expect(find.text(param1), findsOneWidget);
  expect(find.text(param2), findsOneWidget);
  expect(find.byKey(pluginListRetryKey), findsNothing);
}
