import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_ui_harness.dart';
import '../support/search_harness.dart';

/// Usage: no enabled plugin has the texts capability
Future<void> noEnabledPluginHasTheTextsCapability(WidgetTester tester) async {
  // A plugin that only searches audiobooks does not count.
  addSearchPlugin('Mock Store');
  expect(
    pluginScenario.plugins.any(
      (p) => p.capabilities.contains(PluginCapability.texts),
    ),
    isFalse,
  );
}
