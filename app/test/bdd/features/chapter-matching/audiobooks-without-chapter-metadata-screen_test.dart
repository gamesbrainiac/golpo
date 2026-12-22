// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['chapter-matching', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_onefile_audiobook_without_chapters_and_a27chapter_text.dart';
import './../../../steps/the_text_is_linked.dart';
import './../../../steps/the_card_shows_the_nochapters_message_with_the_wholebook_estimate_switch_off_and_the_reader_shows_no_marker_and_does_not_autoscroll.dart';

void main() {
  group('''Audiobooks without chapter metadata''', () {
    testWidgets('''Single file, no chapters''', (tester) async {
      await aOnefileAudiobookWithoutChaptersAndA27chapterText(tester);
      await theTextIsLinked(tester);
      await theCardShowsTheNochaptersMessageWithTheWholebookEstimateSwitchOffAndTheReaderShowsNoMarkerAndDoesNotAutoscroll(
        tester,
      );
    }, tags: ['wip']);
  });
}
