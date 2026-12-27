import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the package of the offered plugin {'LibriVox'} is damaged
Future<void> thePackageOfTheOfferedPluginIsDamaged(
  WidgetTester tester,
  String param1,
) async {
  pluginScenario.damaged.add(pluginScenario.offeredId(param1));
}
