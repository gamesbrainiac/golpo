import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_host_harness.dart';
import '../support/plugin_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the library is opened with no books
Future<void> theLibraryIsOpenedWithNoBooks(WidgetTester tester) => pumpGolpoApp(
  tester,
  overrides: [
    ...pluginHostOverrides(),
    if (hasPluginScenario) ...pluginScenario.overrides(),
  ],
);
