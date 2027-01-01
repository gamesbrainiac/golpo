// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['follow-the-audio', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_links_another_text_to_a_book_that_has_a_map.dart';
import './../../../steps/the_old_map_is_gone_and_the_estimate_uses_the_listeners_own_points_again.dart';
import './../../../steps/the_listener_exports_the_library_while_a_map_is_half_done.dart';
import './../../../steps/the_backup_holds_neither_the_map_nor_words_that_were_heard.dart';

void main() {
  group('''Maps belong to their book''', () {
    testWidgets('''Another text is linked''', (tester) async {
      await theListenerLinksAnotherTextToABookThatHasAMap(tester);
      await theOldMapIsGoneAndTheEstimateUsesTheListenersOwnPointsAgain(tester);
    }, tags: ['wip']);
    testWidgets('''A backup holds no heard words''', (tester) async {
      await theListenerExportsTheLibraryWhileAMapIsHalfDone(tester);
      await theBackupHoldsNeitherTheMapNorWordsThatWereHeard(tester);
    }, tags: ['wip']);
  });
}
