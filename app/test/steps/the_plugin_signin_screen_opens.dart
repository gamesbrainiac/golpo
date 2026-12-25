import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the plugin sign-in screen opens
///
/// The plugin's own screen, with its sign-in started (the same account
/// sign-in its Sign in button runs).
Future<void> thePluginSigninScreenOpens(WidgetTester tester) async {
  final world = outcomeWorld;
  expect(outcomeLocation(tester), pluginDetailLocation(world.pluginId));
  expect(world.accounts.signIns, [world.pluginId]);
}
