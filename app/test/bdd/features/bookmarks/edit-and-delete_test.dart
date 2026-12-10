// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['bookmarks', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_user_changes_a_note_to.dart';
import './../../../steps/the_list_shows.dart';
import './../../../steps/the_user_deletes_a_bookmark_and_taps_undo_within_seconds.dart';
import './../../../steps/the_bookmark_is_restored.dart';

void main() {
  group('''Edit and delete bookmarks''', () {
    testWidgets('''Edit note''', (tester) async {
      await theUserChangesANoteTo(tester, 'Revisit');
      await theListShows(tester, 'Revisit');
    }, tags: ['wip']);
    testWidgets('''Delete with undo''', (tester) async {
      await theUserDeletesABookmarkAndTapsUndoWithinSeconds(tester, 5);
      await theBookmarkIsRestored(tester);
    }, tags: ['wip']);
  });
}
