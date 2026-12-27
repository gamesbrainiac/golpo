// When the Search tab says that no plugin can search (task 2.4 of
// open-store-plugins; design D4 and D8).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_text.dart';
import 'package:golpo_core/golpo_core.dart' show PluginCapability;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';
import '../../support/search_history_harness.dart';

void _expectHint({required bool shown}) {
  expect(
    find.text(SearchScreenText.libraryOnlyMessage),
    shown ? findsOneWidget : findsNothing,
  );
  expect(
    find.text(SearchScreenText.addPlugin),
    shown ? findsOneWidget : findsNothing,
  );
  expect(
    find.text(SearchScreenText.initialMessage),
    shown ? findsNothing : findsOneWidget,
  );
}

void main() {
  testWidgets('no plugin: the hint', (tester) async {
    pluginScenario.plugins.clear();
    await openSearchTab(tester);
    _expectHint(shown: true);
  });

  testWidgets('a plugin that can search: no hint', (tester) async {
    pluginScenario.plugin('Mock Store').state = const PluginEnabled();
    await openSearchTab(tester);
    _expectHint(shown: false);
  });

  testWidgets('the only plugin is turned off: the hint', (tester) async {
    pluginScenario.plugin('Mock Store').state = const PluginDisabledByUser();
    await openSearchTab(tester);
    _expectHint(shown: true);
  });

  testWidgets('the only plugin cannot search: the hint', (tester) async {
    pluginScenario.plugin('Covers')
      ..state = const PluginEnabled()
      ..capabilities = {PluginCapability.metadata};
    await openSearchTab(tester);
    _expectHint(shown: true);
  });

  testWidgets('recent searches are shown instead of the hint', (tester) async {
    pluginScenario.plugins.clear();
    await seedSearchHistory(['dracula']);
    await openSearchTab(tester);
    expect(find.text('dracula'), findsOneWidget);
    expect(find.text(SearchScreenText.libraryOnlyMessage), findsNothing);
  });
}
