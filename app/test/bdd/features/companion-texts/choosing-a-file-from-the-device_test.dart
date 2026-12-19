// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_the_library_book_has_no_linked_text.dart';
import './../../../steps/the_user_picks_a_valid_epub_of_with_the_system_picker.dart';
import './../../../steps/the_file_is_copied_and_validated_and_linked.dart';
import './../../../steps/the_card_shows_the_title_and_the_size.dart';
import './../../../steps/the_user_dismisses_the_system_picker.dart';
import './../../../steps/nothing_is_copied.dart';
import './../../../steps/the_screen_is_unchanged.dart';
import './../../../steps/the_user_picks_a_pdf_with_the_system_picker.dart';
import './../../../steps/the_screen_shows.dart';
import './../../../steps/nothing_is_linked.dart';

void main() {
  group('''Choosing a file from the device''', () {
    testWidgets('''Pick a valid EPUB''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookHasNoLinkedText(
        tester,
        'Dracula',
      );
      await theUserPicksAValidEpubOfWithTheSystemPicker(tester, '2 MB');
      await theFileIsCopiedAndValidatedAndLinked(tester);
      await theCardShowsTheTitleAndTheSize(tester, 'Dracula', '2 MB');
    }, tags: ['wip']);
    testWidgets('''Cancel the picker''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookHasNoLinkedText(
        tester,
        'Dracula',
      );
      await theUserDismissesTheSystemPicker(tester);
      await nothingIsCopied(tester);
      await theScreenIsUnchanged(tester);
    }, tags: ['wip']);
    testWidgets('''Unsupported file chosen''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookHasNoLinkedText(
        tester,
        'Dracula',
      );
      await theUserPicksAPdfWithTheSystemPicker(tester);
      await theScreenShows(tester, 'Golpo can link EPUB, MOBI and TXT files');
      await nothingIsLinked(tester);
    }, tags: ['wip']);
  });
}
