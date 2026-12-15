// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['library-import', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_app_is_not_running.dart';
import './../../../steps/another_app_shares_the_file_to_golpo.dart';
import './../../../steps/the_app_opens.dart';
import './../../../steps/a_book_titled_appears_in_the_library.dart';
import './../../../steps/the_app_is_running.dart';
import './../../../steps/the_book_list_is_on_screen.dart';
import './../../../steps/the_current_tab_is_unchanged.dart';
import './../../../steps/the_audio_of_the_book_is_a_copy_in_golpos_storage.dart';
import './../../../steps/the_library_is_unchanged.dart';
import './../../../steps/i_see_the_message.dart';

void main() {
  group('''Import via share sheet and open-in''', () {
    testWidgets('''Share a file from another app''', (tester) async {
      await theAppIsNotRunning(tester);
      await anotherAppSharesTheFileToGolpo(tester, 'chapter.m4a');
      await theAppOpens(tester);
      await aBookTitledAppearsInTheLibrary(tester, 'chapter');
    }, tags: ['wip']);
    testWidgets('''Share while the app is already running''', (tester) async {
      await theAppIsRunning(tester);
      await theBookListIsOnScreen(tester);
      await anotherAppSharesTheFileToGolpo(tester, 'chapter.m4a');
      await aBookTitledAppearsInTheLibrary(tester, 'chapter');
      await theCurrentTabIsUnchanged(tester);
    }, tags: ['wip']);
    testWidgets('''Shared file is copied''', (tester) async {
      await theAppIsRunning(tester);
      await anotherAppSharesTheFileToGolpo(tester, 'chapter.m4a');
      await theAudioOfTheBookIsACopyInGolposStorage(tester, 'chapter');
    }, tags: ['wip']);
    testWidgets('''Shared file of unsupported type''', (tester) async {
      await theAppIsRunning(tester);
      await anotherAppSharesTheFileToGolpo(tester, 'notes.pdf');
      await theLibraryIsUnchanged(tester);
      await iSeeTheMessage(tester, 'This format is not supported');
    }, tags: ['wip']);
  });
}
