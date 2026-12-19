import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: only the built-in plugins and {'Restore built-in plugins'} are shown
Future<void> onlyTheBuiltinPluginsAndAreShown(
  WidgetTester tester,
  String param1,
) async {
  for (final id in pluginScenario.builtIns) {
    expect(find.byKey(builtInRowKey(id)), findsOneWidget, reason: id);
  }
  expect(find.byKey(addPluginBuiltInsKey), findsOneWidget);
  expect(
    find.descendant(
      of: find.byKey(addPluginRestoreKey),
      matching: find.text(param1),
    ),
    findsOneWidget,
  );
}
