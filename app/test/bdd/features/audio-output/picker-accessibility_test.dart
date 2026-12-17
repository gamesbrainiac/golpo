// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['audio-output', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/focus_moves_to_the_current_row.dart';
import './../../../steps/it_reads.dart';
import './../../../steps/a_screen_reader_is_on_and_audio_plays_on_the_speaker.dart';
import './../../../steps/audio_moves_to_wired_headphones.dart';
import './../../../steps/it_announces.dart';
import './../../../steps/text_size_is_percent.dart';
import './../../../steps/the_picker_is_opened.dart';
import './../../../steps/names_wrap_without_clipping_and_each_row_is_at_least_points_tall.dart';

void main() {
  group('''Picker accessibility''', () {
    testWidgets('''Row label''', (tester) async {
      await aScreenReaderIsOn(tester);
      await focusMovesToTheCurrentRow(tester);
      await itReads(tester, 'AirPods Pro, Bluetooth, selected');
    }, tags: ['wip']);
    testWidgets('''Announcement''', (tester) async {
      await aScreenReaderIsOnAndAudioPlaysOnTheSpeaker(tester);
      await audioMovesToWiredHeadphones(tester);
      await itAnnounces(tester, 'Playing on headphones');
    }, tags: ['wip']);
    testWidgets('''Targets and text size''', (tester) async {
      await textSizeIsPercent(tester, 200);
      await thePickerIsOpened(tester);
      await namesWrapWithoutClippingAndEachRowIsAtLeastPointsTall(tester, 44);
    }, tags: ['wip']);
  });
}
