import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';
import '../support/search_harness.dart';

/// Usage: the texts plugin {'Project Gutenberg'} is enabled
///
/// While the screen is open: the host tells the screens that plugins changed.
Future<void> theTextsPluginIsEnabled(WidgetTester tester, String param1) async {
  addTextsPlugin(param1);
  searchScenario.textPort.handlers[pluginScenario.plugin(param1).id] = (
    _,
  ) async => textPageOf([textItem('g345')]);
  pluginScenario.host.announceChange();
  await tester.pumpAndSettle();
}
