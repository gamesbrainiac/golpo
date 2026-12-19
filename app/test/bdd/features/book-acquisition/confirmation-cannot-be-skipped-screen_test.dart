// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-acquisition', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_plugin_has_an_enum_setting.dart';
import './../../../steps/the_user_opens_the_settings_of_and_the_app_settings.dart';
import './../../../steps/no_option_to_skip_or_reduce_spend_confirmation_is_present.dart';

void main() {
  group('''Confirmation cannot be skipped screen''', () {
    testWidgets('''No skip setting exists''', (tester) async {
      await thePluginHasAnEnumSetting(tester, 'Mock Store', 'region');
      await theUserOpensTheSettingsOfAndTheAppSettings(tester, 'Mock Store');
      await noOptionToSkipOrReduceSpendConfirmationIsPresent(tester);
    }, tags: ['wip']);
  });
}
