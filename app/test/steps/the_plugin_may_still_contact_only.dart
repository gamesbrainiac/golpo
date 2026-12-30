import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';

import '../support/plugin_ui_harness.dart';
import 'an_installed_plugin_that_declares_only.dart';

/// Usage: the plugin may still contact only {'api.example.org'}
///
/// What the host was asked to store, and what the access list says.
Future<void> thePluginMayStillContactOnly(
  WidgetTester tester,
  String param1,
) async {
  final plugin = pluginScenario.plugin(listingPlugin);
  expect(plugin.anyWebsiteAllowed, isFalse);
  expect(plugin.network, [param1]);
  expect(find.byKey(accessAnyWebsiteKey, skipOffstage: false), findsNothing);
  expect(
    find.byKey(accessDomainKey(param1), skipOffstage: false),
    findsOneWidget,
  );
}
