// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-host-api', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_credit_alert_for_naming_lost_credits.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_alert.dart';
import './../../../steps/it_reads_the_plugin_name_and_the_credits_lost.dart';
import './../../../steps/the_action_has_a_pt_target.dart';

void main() {
  group('''Credit alert accessibility''', () {
    testWidgets('''Alert is accessible''', (tester) async {
      await aCreditAlertForNamingLostCredits(tester, 'Mock Store', 2);
      await aScreenReaderIsOn(tester);
      await aScreenReaderFocusesTheAlert(tester);
      await itReadsThePluginNameAndTheCreditsLost(tester);
      await theActionHasAPtTarget(tester, 'Review plugin', 44);
    }, tags: ['wip']);
  });
}
