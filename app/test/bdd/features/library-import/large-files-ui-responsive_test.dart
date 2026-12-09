// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_running.dart';
import './../../../steps/a_gb_m4b_file_is_being_imported.dart';
import './../../../steps/i_scroll_the_library_list.dart';
import './../../../steps/i_tap_the_destination.dart';
import './../../../steps/the_tab_is_shown.dart';

void main() {
  group('''Keep the UI responsive on very large files''', () {
    testWidgets('''Importing a 3 GB file''', (tester) async {
      await theAppIsRunning(tester);
      await aGbM4bFileIsBeingImported(tester, 3);
      await iScrollTheLibraryList(tester);
      await iTapTheDestination(tester, 'Settings');
      await theTabIsShown(tester, 'Settings');
    }, tags: ['wip']);
  });
}
