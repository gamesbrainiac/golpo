// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_link_a_text_screen_shows_the_text_result_by_in_from_in_the_formats.dart';
import './../../../steps/a_screen_reader_focuses_the_text_result.dart';
import './../../../steps/it_reads_as_one_phrase.dart';
import './../../../steps/the_book_detail_screen_of_the_library_book_has_no_linked_text.dart';
import './../../../steps/a_link_to_completes.dart';
import './../../../steps/a_liveregion_announcement_reads.dart';
import './../../../steps/a_link_to_fails.dart';
import './../../../steps/a_liveregion_announcement_states_the_failure.dart';
import './../../../steps/the_system_text_scale_is.dart';
import './../../../steps/the_link_a_text_screen_opens_for.dart';
import './../../../steps/no_text_is_clipped.dart';
import './../../../steps/every_action_remains_reachable.dart';

void main() {
  group('''Accessibility of linking flows''', () {
    testWidgets('''Result row semantics''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theLinkATextScreenShowsTheTextResultByInFromInTheFormats(
        tester,
        'Dracula',
        'Bram Stoker',
        'English',
        'Project Gutenberg',
        'EPUB 1.1 MB and TXT 800 KB',
      );
      await aScreenReaderFocusesTheTextResult(tester, 'Dracula');
      await itReadsAsOnePhrase(
        tester,
        'Dracula, Bram Stoker, English, EPUB 1.1 MB and TXT 800 KB, Free text',
      );
    }, tags: ['wip']);
    testWidgets('''Outcome announced''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookDetailScreenOfTheLibraryBookHasNoLinkedText(
        tester,
        'Dracula',
      );
      await aLinkToCompletes(tester, 'Dracula');
      await aLiveregionAnnouncementReads(tester, 'Text linked to Dracula');
      await aLinkToFails(tester, 'Dracula');
      await aLiveregionAnnouncementStatesTheFailure(tester);
    }, tags: ['wip']);
    testWidgets('''Large text''', (tester) async {
      await theSystemTextScaleIs(tester, 200);
      await theLinkATextScreenOpensFor(tester, 'Dracula');
      await noTextIsClipped(tester);
      await everyActionRemainsReachable(tester);
    }, tags: ['wip']);
  });
}
