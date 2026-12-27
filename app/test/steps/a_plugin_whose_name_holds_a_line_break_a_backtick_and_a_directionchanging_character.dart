import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: a plugin whose name holds {'&body='}, a line break, a backtick, {'@someone'} and a direction-changing character
Future<void>
aPluginWhoseNameHoldsALineBreakABacktickAndADirectionchangingCharacter(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  pluginScenario.plugin(hostileName(param1, param2));
}
