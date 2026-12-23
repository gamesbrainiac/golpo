import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

import '../support/plugin_ui_harness.dart';
import '../support/preparing_world.dart';

/// Usage: {'Plugin settings'} opens the {'LibriVox'} detail screen
Future<void> opensTheDetailScreen(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  await tapBookButton(tester, param1);
  await tester.pumpAndSettle();
  final screen = tester.widget<PluginDetailScreen>(
    find.byType(PluginDetailScreen),
  );
  expect(screen.pluginId, pluginScenario.plugin(param2).id);
  expect(pluginDetailLocation(screen.pluginId), isNotEmpty);
}
