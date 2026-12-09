// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-organization', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_has_a_folder_containing_a_folder.dart';
import './../../../steps/the_user_opens_the_folder.dart';
import './../../../steps/the_title_bar_shows_the_path.dart';
import './../../../steps/the_user_taps_the_back_control.dart';

void main() {
  group('''Navigate nested folders''', () {
    testWidgets('''Navigate into nested folder''', (tester) async {
      await theLibraryHasAFolderContainingAFolder(tester, 'Sci-fi', 'Classics');
      await theUserOpensTheFolder(tester, 'Sci-fi');
      await theUserOpensTheFolder(tester, 'Classics');
      await theTitleBarShowsThePath(tester, 'Sci-fi / Classics');
      await theUserTapsTheBackControl(tester);
      await theTitleBarShowsThePath(tester, 'Sci-fi');
    }, tags: ['wip']);
  });
}
