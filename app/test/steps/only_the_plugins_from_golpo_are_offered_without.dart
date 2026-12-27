import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: only the plugins from Golpo are offered, without {'Restore built-in plugins'}
Future<void> onlyThePluginsFromGolpoAreOfferedWithout(
  WidgetTester tester,
  String param1,
) async {
  for (final id in pluginScenario.builtIns) {
    expect(find.byKey(offeredEntryKey(id)), findsOneWidget, reason: id);
  }
  expect(find.byKey(offeredPluginsKey), findsOneWidget);
  expect(find.byKey(addPluginBuiltInsKey), findsNothing);
  expect(find.text(param1), findsNothing);
}
