// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_theme_setting_is.dart';
import './../../../steps/the_device_is_in_mode.dart';
import './../../../steps/the_device_switches_to_mode.dart';
import './../../../steps/the_app_uses_the_theme_without_restart.dart';
import './../../../steps/i_select_the_theme_setting.dart';
import './../../../steps/the_app_is_restarted.dart';
import './../../../steps/the_app_uses_the_theme.dart';

void main() {
  group('''Theme''', () {
    testWidgets('''Following the system''', (tester) async {
      await theThemeSettingIs(tester, 'System');
      await theDeviceIsInMode(tester, 'dark');
      await theDeviceSwitchesToMode(tester, 'light');
      await theAppUsesTheThemeWithoutRestart(tester, 'light');
    }, tags: ['wip']);
    testWidgets('''Explicit choice persists''', (tester) async {
      await theDeviceIsInMode(tester, 'light');
      await iSelectTheThemeSetting(tester, 'Dark');
      await theAppIsRestarted(tester);
      await theAppUsesTheTheme(tester, 'dark');
    }, tags: ['wip']);
  });
}
