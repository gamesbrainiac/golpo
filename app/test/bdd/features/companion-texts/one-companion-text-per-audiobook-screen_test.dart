// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['companion-texts', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_library_holds_the_book_and_an_unlinked_text.dart';
import './../../../steps/the_user_browses_the_library_tab_the_search_tab_and_settings.dart';
import './../../../steps/no_control_opens_a_text_that_is_not_linked_to_an_audiobook.dart';

void main() {
  group('''One companion text per audiobook screen''', () {
    testWidgets('''No standalone reading''', (tester) async {
      await theLibraryHoldsTheBookAndAnUnlinkedText(
        tester,
        'Dracula',
        'Dracula',
      );
      await theUserBrowsesTheLibraryTabTheSearchTabAndSettings(tester);
      await noControlOpensATextThatIsNotLinkedToAnAudiobook(tester);
    }, tags: ['wip']);
  });
}
