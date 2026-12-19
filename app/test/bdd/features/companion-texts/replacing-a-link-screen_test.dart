// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_detail_screen_of_the_library_book_is_linked_to_the_epub_of_from_with_of_chapters_matched.dart';
import './../../../steps/the_user_chose_a_new_text_to_link_over_it_and_the_replace_confirmation_is_shown.dart';
import './../../../steps/the_user_cancels_the_replace_confirmation.dart';
import './../../../steps/no_download_or_copy_starts.dart';

void main() {
  group('''Replacing a link screen''', () {
    testWidgets('''Cancel replacement''', (tester) async {
      await theBookDetailScreenOfTheLibraryBookIsLinkedToTheEpubOfFromWithOfChaptersMatched(
        tester,
        'Dracula',
        'Dracula',
        '1.1 MB',
        'Project Gutenberg',
        24,
        24,
      );
      await theUserChoseANewTextToLinkOverItAndTheReplaceConfirmationIsShown(
        tester,
      );
      await theUserCancelsTheReplaceConfirmation(tester);
      await noDownloadOrCopyStarts(tester);
    }, tags: ['wip']);
  });
}
