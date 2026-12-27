import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

/// Usage: the Plugins screen offers {'Add plugin'} and no {'Restore built-in plugins'}
Future<void> thePluginsScreenOffersAndNo(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final empty = find.byKey(pluginListEmptyKey);
  expect(empty, findsOneWidget);
  expect(
    find.descendant(of: empty, matching: find.text(param1)),
    findsOneWidget,
  );
  expect(find.text(param2), findsNothing);
}
