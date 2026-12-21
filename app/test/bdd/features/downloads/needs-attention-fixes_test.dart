// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_downloads_tab_shows_needing_signin.dart';
import './../../../steps/the_user_taps_and_completes_signin.dart';
import './../../../steps/the_entry_resumes_automatically_from_its_saved_offset.dart';
import './../../../steps/a_plugin_error_message_that_contains_markup.dart';
import './../../../steps/the_downloads_tab_is_displayed.dart';
import './../../../steps/the_message_is_displayed_literally.dart';
import './../../../steps/the_message_is_truncated_to_characters_and_attributed_to_the_plugin.dart';
import './../../../steps/entries_need_attention_for_the_same_plugin_signin.dart';
import './../../../steps/the_user_completes_one_signin.dart';
import './../../../steps/all_entries_resume.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_focuses_the_fix_action.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/the_fix_action_has_a_target_of_at_least_points.dart';

void main() {
  group('''Needs attention fixes''', () {
    testWidgets('''Sign in fixes an entry''', (tester) async {
      await theDownloadsTabShowsNeedingSignin(tester, 'Dracula');
      await theUserTapsAndCompletesSignin(tester, 'Sign in');
      await theEntryResumesAutomaticallyFromItsSavedOffset(tester);
    }, tags: ['wip']);
    testWidgets('''Plugin message is plain text''', (tester) async {
      await aPluginErrorMessageThatContainsMarkup(tester);
      await theDownloadsTabIsDisplayed(tester);
      await theMessageIsDisplayedLiterally(tester);
      await theMessageIsTruncatedToCharactersAndAttributedToThePlugin(
        tester,
        200,
      );
    }, tags: ['wip']);
    testWidgets('''Several failures''', (tester) async {
      await entriesNeedAttentionForTheSamePluginSignin(tester, 3);
      await theUserCompletesOneSignin(tester);
      await allEntriesResume(tester, 3);
    }, tags: ['wip']);
    testWidgets('''Fix actions are accessible''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabShowsNeedingSignin(tester, 'Dracula');
      await aScreenReaderFocusesTheFixAction(tester);
      await itReads(tester, 'Sign in to continue Dracula');
      await theFixActionHasATargetOfAtLeastPoints(tester, 44);
    }, tags: ['wip']);
  });
}
