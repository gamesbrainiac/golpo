import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: a screen reader traverses the detail screen of {'Mock Store'}
Future<void> aScreenReaderTraversesTheDetailScreenOf(
  WidgetTester tester,
  String param1,
) async {
  final plugin = pluginScenario.plugin(param1);
  if (plugin.settings.isEmpty) plugin.settings = [enumSetting('region')];
  plugin.account = signedInSnapshot('Ada', 120, 7, const Duration(minutes: 5));
  await openPluginScreen(tester, pluginDetailLocation(plugin.id));
}
