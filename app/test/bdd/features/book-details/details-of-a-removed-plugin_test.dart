// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['book-details', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_removes_a_plugin_that_filled_details_and_leaves_the_switch_off.dart';
import './../../../steps/the_books_keep_those_details.dart';
import './../../../steps/the_user_removes_a_plugin_that_filled_details_of_books_and_turns_the_switch_on.dart';
import './../../../steps/its_details_and_covers_are_gone_from_those_books_and_values_from_the_user_and_from_the_files_are_still_there.dart';

void main() {
  group('''Details of a removed plugin''', () {
    testWidgets('''The details stay''', (tester) async {
      await theUserRemovesAPluginThatFilledDetailsAndLeavesTheSwitchOff(tester);
      await theBooksKeepThoseDetails(tester);
    }, tags: ['wip']);
    testWidgets('''The details go with the plugin''', (tester) async {
      await theUserRemovesAPluginThatFilledDetailsOfBooksAndTurnsTheSwitchOn(
        tester,
        3,
      );
      await itsDetailsAndCoversAreGoneFromThoseBooksAndValuesFromTheUserAndFromTheFilesAreStillThere(
        tester,
        3,
      );
    }, tags: ['wip']);
  });
}
