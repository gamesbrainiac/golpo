// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_screen_is_open.dart';
import './../../../steps/getdownload_of_fails_twice_with_and_retryafterseconds_and_then_returns_a_descriptor.dart';
import './../../../steps/the_user_taps_on_the_book_screen.dart';
import './../../../steps/the_book_screen_shows_for_about_a_minute.dart';
import './../../../steps/the_book_screen_then_shows.dart';
import './../../../steps/the_book_screen_shows.dart';
import './../../../steps/no_further_getdownload_call_is_made.dart';
import './../../../steps/the_book_screen_offers_again.dart';
import './../../../steps/getdownload_of_keeps_failing_with_for_minutes.dart';
import './../../../steps/the_book_screen_offers_and.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/the_book_screen_enters.dart';
import './../../../steps/a_polite_announcement_reads.dart';
import './../../../steps/the_announcement_is_made_once.dart';
import './../../../steps/the_button_tap_target_is_at_least_points.dart';

void main() {
  group('''Preparing a download''', () {
    testWidgets('''Provider ready after two waits''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfFailsTwiceWithAndRetryaftersecondsAndThenReturnsADescriptor(
        tester,
        'LibriVox',
        'rate-limited',
        30,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theBookScreenShowsForAboutAMinute(tester, 'Preparing download');
      await theBookScreenThenShows(tester, 'Added to downloads');
    }, tags: ['wip']);
    testWidgets('''Cancel while preparing''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await theBookScreenShows(tester, 'Preparing download');
      await theUserTapsOnTheBookScreen(tester, 'Cancel');
      await noFurtherGetdownloadCallIsMade(tester);
      await theBookScreenOffersAgain(tester, 'Download');
    }, tags: ['wip']);
    testWidgets('''Preparing takes too long''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfKeepsFailingWithForMinutes(
        tester,
        'LibriVox',
        'rate-limited',
        30,
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theBookScreenShows(tester, 'This is taking longer than usual');
      await theBookScreenOffersAnd(tester, 'Try again', 'Plugin settings');
    }, tags: ['wip']);
    testWidgets('''Preparing is announced''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theBookScreenIsOpen(tester, 'LibriVox');
      await theBookScreenEnters(tester, 'Preparing download');
      await aPoliteAnnouncementReads(tester, 'Preparing download');
      await theAnnouncementIsMadeOnce(tester);
      await theButtonTapTargetIsAtLeastPoints(tester, 'Cancel', 44);
    }, tags: ['wip']);
  });
}
