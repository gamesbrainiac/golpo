// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_book_screen_is_open.dart';
import './../../../steps/getdownload_of_rejects_with.dart';
import './../../../steps/the_user_taps_on_the_book_screen.dart';
import './../../../steps/the_book_screen_shows.dart';
import './../../../steps/opens_the_detail_screen.dart';
import './../../../steps/the_book_screen_offers_and.dart';
import './../../../steps/getdownload_of_rejects_with_and_reason.dart';
import './../../../steps/the_book_screen_offers_neither_nor.dart';
import './../../../steps/the_book_screen_offers_again.dart';
import './../../../steps/the_downloads_tab_shows_a_entry_whose_link_needs_a_refresh.dart';
import './../../../steps/the_link_of_that_entry_is_refreshed.dart';
import './../../../steps/the_entry_shows_with_the_action.dart';

void main() {
  group('''Fixes for a plugin without an account''', () {
    testWidgets('''First download with a bad key''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfRejectsWith(tester, 'LibriVox', 'auth-required');
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theBookScreenShows(tester, 'Check this plugin\'s settings');
      await opensTheDetailScreen(tester, 'Plugin settings', 'LibriVox');
    });
    testWidgets('''Provider cannot prepare the download''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfRejectsWith(tester, 'LibriVox', 'not-entitled');
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theBookScreenShows(
        tester,
        'LibriVox could not prepare this download. Its activity log says why.',
      );
      await theBookScreenOffersAnd(tester, 'Try again', 'Plugin settings');
    });
    testWidgets('''Provider cannot be reached''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfRejectsWith(tester, 'LibriVox', 'network');
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theBookScreenShows(
        tester,
        'LibriVox could not be reached. Try again.',
      );
      await theBookScreenOffersAnd(tester, 'Try again', 'Plugin settings');
    });
    testWidgets('''Recording not available from the plugin''', (tester) async {
      await theBookScreenIsOpen(tester, 'LibriVox');
      await getdownloadOfRejectsWithAndReason(
        tester,
        'LibriVox',
        'not-entitled',
        'not-found',
      );
      await theUserTapsOnTheBookScreen(tester, 'Download');
      await theBookScreenShows(
        tester,
        'This title is not available from LibriVox right now.',
      );
      await theBookScreenOffersNeitherNor(
        tester,
        'Plugin settings',
        'Try again',
      );
      await theBookScreenOffersAgain(tester, 'Download');
    }, tags: ['wip']);
    testWidgets('''Refresh with a key that was revoked''', (tester) async {
      await theDownloadsTabShowsAEntryWhoseLinkNeedsARefresh(
        tester,
        'LibriVox',
      );
      await getdownloadOfRejectsWith(tester, 'LibriVox', 'auth-required');
      await theLinkOfThatEntryIsRefreshed(tester);
      await theEntryShowsWithTheAction(
        tester,
        'Needs attention: Check this plugin\'s settings',
        'Plugin settings',
      );
    });
  });
}
