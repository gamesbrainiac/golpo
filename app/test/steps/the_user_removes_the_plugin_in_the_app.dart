import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the user removes the plugin {'LibriVox'} in the app
Future<void> theUserRemovesThePluginInTheApp(
  WidgetTester tester,
  String param1,
) async {
  final world = await wipeWorldOf(tester, param1);
  final outcome = await tester.runAsync(
    () => wipePortOf(world).remove(wipeWorldPluginId),
  );
  expect(outcome, isA<Removed>());
}
