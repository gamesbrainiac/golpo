import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_access_section.dart';
import 'package:golpo/features/plugins/detail/plugin_any_website_row.dart';

import '../support/plugin_ui_harness.dart';

/// How many of the pages that [thePageOfEachIsOpened] opened had the switch.
int pagesWithAnyWebsiteSwitch = 0;

/// Usage: the page of each is opened
Future<void> thePageOfEachIsOpened(WidgetTester tester) async {
  pagesWithAnyWebsiteSwitch = 0;
  expect(pluginScenario.plugins, hasLength(2));
  for (final plugin in pluginScenario.plugins) {
    await openPluginScreen(tester, detailLocationOf(plugin.name));
    await showInPluginDetail(tester, find.byKey(accessSectionKey));
    if (find
        .byType(PluginAnyWebsiteRow, skipOffstage: false)
        .evaluate()
        .isNotEmpty) {
      pagesWithAnyWebsiteSwitch++;
    }
  }
}
