import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_details_removal_harness.dart';

/// Usage: the user removes a plugin that filled details and leaves the switch off
Future<void> theUserRemovesAPluginThatFilledDetailsAndLeavesTheSwitchOff(
  WidgetTester tester,
) => removePluginWithDetailsSwitchOff(tester);
