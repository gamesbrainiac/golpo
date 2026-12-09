// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running.dart';
import './../../../steps/i_see_text.dart';

void main() {
  group('''Pipeline sample widget feature''', () {
    testWidgets('''Sample app shows its prompt text''', (tester) async {
      await theAppIsRunning(tester);
      await iSeeText(tester, 'You have pushed the button this many times:');
    });
  });
}
