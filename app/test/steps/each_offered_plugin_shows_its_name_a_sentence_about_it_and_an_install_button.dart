import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: each offered plugin shows its name, a sentence about it and an Install button
Future<void> eachOfferedPluginShowsItsNameASentenceAboutItAndAnInstallButton(
  WidgetTester tester,
) async {
  expectOfferedEntries(tester);
}
