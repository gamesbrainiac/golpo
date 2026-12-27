import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the offered plugin {'Open Library'} can still be installed
Future<void> theOfferedPluginCanStillBeInstalled(
  WidgetTester tester,
  String param1,
) async {
  await tapOfferedInstall(tester, param1);
  await answerConsent(tester, consentInstallKey);
  expect(pluginScenario.plugins.single.id, pluginScenario.offeredId(param1));
}
