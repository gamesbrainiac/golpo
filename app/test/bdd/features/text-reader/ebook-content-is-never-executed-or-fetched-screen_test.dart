// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['text-reader', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_text_tab_is_open_on_a_chapter_with_a_link_to.dart';
import './../../../steps/the_user_taps_the_link.dart';
import './../../../steps/a_confirmation_shows_the_full_address.dart';
import './../../../steps/the_page_opens_in_the_system_browser_only_after_the_user_confirms.dart';
import './../../../steps/network_monitoring_is_on.dart';
import './../../../steps/a_book_is_read_in_the_text_tab.dart';
import './../../../steps/the_reader_makes_no_network_request.dart';

void main() {
  group('''Ebook content in the reader is never executed or fetched''', () {
    testWidgets('''External link''', (tester) async {
      await theTextTabIsOpenOnAChapterWithALinkTo(
        tester,
        'https://example.org/page',
      );
      await theUserTapsTheLink(tester);
      await aConfirmationShowsTheFullAddress(
        tester,
        'https://example.org/page',
      );
      await thePageOpensInTheSystemBrowserOnlyAfterTheUserConfirms(tester);
    }, tags: ['security']);
    testWidgets('''Offline reading makes no requests''', (tester) async {
      await networkMonitoringIsOn(tester);
      await aBookIsReadInTheTextTab(tester);
      await theReaderMakesNoNetworkRequest(tester);
    }, tags: ['security']);
  });
}
