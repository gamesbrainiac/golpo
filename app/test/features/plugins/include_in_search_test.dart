// The "Include in search" switch on a plugin's detail screen (task 1.16 of
// add-search-and-downloads; spec "Choosing search sources"). It shares its
// choice with the sources sheet: toggling one is seen by the other.
import 'dart:async' show unawaited;
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart'
    show detailListKey;
import 'package:golpo/features/plugins/detail/plugin_include_in_search.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart'
    show pluginDetailLocation;
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/player_ui_harness.dart'
    show ensureScreenReader, releaseScreenReader;
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';

/// The detail screen of the scenario's plugin [name].
Future<void> _openDetail(WidgetTester tester, String name) => openPluginScreen(
  tester,
  pluginDetailLocation(pluginScenario.plugin(name).id),
);

Finder _rowSwitch(String name) => find.descendant(
  of: find.byKey(pluginIncludeInSearchRowKey(pluginScenario.plugin(name).id)),
  matching: find.byType(Switch),
);

/// Opens the sources sheet over the detail screen, in the same widget tree,
/// so both read the one [SearchPreferences] the app holds.
Future<void> _openSheetOverDetail(WidgetTester tester) async {
  unawaited(showSearchSourcesSheet(tester.element(find.byKey(detailListKey))));
  await tester.pumpAndSettle();
  expect(find.byKey(searchSourcesSheetKey), findsOneWidget);
}

bool _detailSwitchOn(WidgetTester tester, String name) =>
    tester.widget<Switch>(_rowSwitch(name)).value;

bool _sheetSwitchOn(WidgetTester tester, String name) => tester
    .widget<Switch>(
      find.byKey(searchSourceToggleKey(pluginScenario.plugin(name).id)),
    )
    .value;

void main() {
  testWidgets('a search plugin shows the Include in search switch', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    await _openDetail(tester, 'Mock Store');
    expect(find.text(includeInSearchLabel), findsOneWidget);
    expect(_rowSwitch('Mock Store'), findsOneWidget);
    expect(_detailSwitchOn(tester, 'Mock Store'), isTrue);
  });

  testWidgets('a texts plugin shows the Include in search switch', (
    tester,
  ) async {
    addTextsPlugin('Gutenberg');
    await _openDetail(tester, 'Gutenberg');
    expect(find.text(includeInSearchLabel), findsOneWidget);
    expect(_rowSwitch('Gutenberg'), findsOneWidget);
  });

  testWidgets('a plugin with neither capability shows no such switch', (
    tester,
  ) async {
    pluginScenario.plugin('Clock').capabilities = {PluginCapability.account};
    await _openDetail(tester, 'Clock');
    expect(find.text(includeInSearchLabel), findsNothing);
    expect(
      find.byKey(
        pluginIncludeInSearchRowKey(pluginScenario.plugin('Clock').id),
      ),
      findsNothing,
    );
  });

  testWidgets('the row is at least 44 pt high and names the plugin and state', (
    tester,
  ) async {
    ensureScreenReader(tester);
    addSearchPlugin('Mock Store');
    await _openDetail(tester, 'Mock Store');
    final id = pluginScenario.plugin('Mock Store').id;
    final size = tester.getSize(find.byKey(pluginIncludeInSearchRowKey(id)));
    expect(size.height, greaterThanOrEqualTo(44));
    final node = tester.getSemantics(
      find.bySemanticsLabel('Include Mock Store in search'),
    );
    expect(node.flagsCollection.isToggled, Tristate.isTrue);
    await tester.tap(_rowSwitch('Mock Store'));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Include Mock Store in search'))
          .flagsCollection
          .isToggled,
      Tristate.isFalse,
    );
    releaseScreenReader();
  });

  testWidgets('switching off here is seen by the sources sheet', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    await _openDetail(tester, 'Mock Store');
    await tester.tap(_rowSwitch('Mock Store'));
    await tester.pumpAndSettle();
    expect(_detailSwitchOn(tester, 'Mock Store'), isFalse);

    await _openSheetOverDetail(tester);
    expect(_sheetSwitchOn(tester, 'Mock Store'), isFalse);
  });

  testWidgets('switching off in the sources sheet is seen here', (
    tester,
  ) async {
    addSearchPlugin('Mock Store');
    await _openDetail(tester, 'Mock Store');
    await _openSheetOverDetail(tester);
    await tester.tap(
      find.byKey(searchSourceToggleKey(pluginScenario.plugin('Mock Store').id)),
    );
    await tester.pumpAndSettle();
    expect(_sheetSwitchOn(tester, 'Mock Store'), isFalse);

    // Close the sheet (a tap outside it) and look at the detail screen again.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(searchSourcesSheetKey), findsNothing);
    expect(_detailSwitchOn(tester, 'Mock Store'), isFalse);
  });
}
