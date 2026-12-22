// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_playing_book_whose_linked_text_file_was_removed_from_storage.dart';
import './../../../steps/the_text_tab_opens.dart';
import './../../../steps/it_shows_with_or.dart';
import './../../../steps/playback_is_unaffected.dart';
import './../../../steps/a_playing_book_whose_text_converter_throws_while_opening_a_chapter.dart';
import './../../../steps/the_text_tab_shows_with_and.dart';
import './../../../steps/the_audio_keeps_playing.dart';

void main() {
  group('''Reader states and failures''', () {
    testWidgets('''File missing''', (tester) async {
      await aPlayingBookWhoseLinkedTextFileWasRemovedFromStorage(tester);
      await theTextTabOpens(tester);
      await itShowsWithOr(
        tester,
        'Text file missing',
        'Download again',
        'Add the file again',
      );
      await playbackIsUnaffected(tester);
    }, tags: ['wip']);
    testWidgets('''Reader crash is contained''', (tester) async {
      await aPlayingBookWhoseTextConverterThrowsWhileOpeningAChapter(tester);
      await theTextTabOpens(tester);
      await theTextTabShowsWithAnd(
        tester,
        'This text could not be opened',
        'Retry',
        'Unlink',
      );
      await theAudioKeepsPlaying(tester);
    }, tags: ['wip']);
  });
}
