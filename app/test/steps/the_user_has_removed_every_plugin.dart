import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the user has removed every plugin
Future<void> theUserHasRemovedEveryPlugin(WidgetTester tester) async {
  pluginScenario.plugins.clear();
}
