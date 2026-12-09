// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_shows_the_folder_with_the_rows_of_and_selected.dart';
import './../../../steps/the_device_is_rotated_to.dart';
import './../../../steps/the_list_uses_columns_beside_the_navigation_rail.dart';
import './../../../steps/the_selection_and_scroll_position_are_kept.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/the_duplicate_dialog_opens.dart';
import './../../../steps/the_dialog_content_scrolls.dart';
import './../../../steps/the_dialog_buttons_stay_reachable.dart';

void main() {
  group('''Landscape layouts''', () {
    testWidgets('''Rotate the library''', (tester) async {
      await theLibraryShowsTheFolderWithTheRowsOfAndSelected(
        tester,
        'Sci-fi',
        'Dune',
        'Emma',
      );
      await theDeviceIsRotatedTo(tester, 'landscape');
      await theListUsesColumnsBesideTheNavigationRail(tester);
      await theSelectionAndScrollPositionAreKept(tester);
    }, tags: ['wip']);
    testWidgets('''Dialogs in landscape''', (tester) async {
      await theDeviceIsRotatedTo(tester, 'landscape');
      await theSystemTextScaleIs(tester, 200);
      await theDuplicateDialogOpens(tester);
      await theDialogContentScrolls(tester);
      await theDialogButtonsStayReachable(tester);
    }, tags: ['wip']);
  });
}
