// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_plugin_is_firstparty_and_enabled.dart';
import './../../../steps/a_screen_reader_focuses_the_plugin_row_of.dart';
import './../../../steps/it_announces_the_plugin_name_trust_level_and_enabled_state_together.dart';
import './../../../steps/the_plugin_is_enabled.dart';
import './../../../steps/a_screen_reader_focuses_the_toggle_of.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_toggle_is_a_switch_with_a_pt_target.dart';

void main() {
  group('''Plugin list accessibility''', () {
    testWidgets('''Trust badge is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await thePluginIsFirstpartyAndEnabled(tester, 'Mock Store');
      await aScreenReaderFocusesThePluginRowOf(tester, 'Mock Store');
      await itAnnouncesThePluginNameTrustLevelAndEnabledStateTogether(tester);
    }, tags: ['wip']);
    testWidgets('''Toggle is accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await thePluginIsEnabled(tester, 'Mock Store');
      await aScreenReaderFocusesTheToggleOf(tester, 'Mock Store');
      await itReads(tester, 'Mock Store, on');
      await theToggleIsASwitchWithAPtTarget(tester, 44);
    }, tags: ['wip']);
  });
}
