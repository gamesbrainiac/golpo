import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: the plugin row of {'Gutenberg'} shows the capability chip {'Texts'}
Future<void> thePluginRowOfShowsTheCapabilityChip(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final id = pluginScenario.plugin(param1).id;
  final capability = PluginCapability.values.firstWhere(
    (c) => capabilityLabel(c) == param2,
  );
  final chip = find.byKey(pluginChipKey(id, capability));
  expect(chip, findsOneWidget, reason: param2);
  expect(
    find.descendant(of: chip, matching: find.text(param2)),
    findsOneWidget,
    reason: param2,
  );
}
