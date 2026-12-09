// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running_on_the_tab.dart';
import './../../../steps/i_tap_the_destination.dart';
import './../../../steps/the_app_version_and_build_number_are_visible.dart';

void main() {
  group('''About and diagnostics''', () {
    testWidgets('''Viewing version''', (tester) async {
      await theAppIsRunningOnTheTab(tester, 'Library');
      await iTapTheDestination(tester, 'Settings');
      await theAppVersionAndBuildNumberAreVisible(tester);
    }, tags: ['wip']);
  });
}
