// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open_on_a_chapter_with_a_note_reference.dart';
import './../../../steps/the_user_taps_the_note_reference.dart';
import './../../../steps/the_reader_jumps_to_the_note.dart';
import './../../../steps/a_back_control_returns_to_the_previous_place.dart';

void main() {
  group('''EPUB internal links in the reader''', () {
    testWidgets('''Follow a footnote''', (tester) async {
      await theTextTabIsOpenOnAChapterWithANoteReference(tester);
      await theUserTapsTheNoteReference(tester);
      await theReaderJumpsToTheNote(tester);
      await aBackControlReturnsToThePreviousPlace(tester);
    }, tags: ['wip']);
  });
}
