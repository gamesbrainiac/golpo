// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/two_partial_downloads_use_mb_and_downloaded_books_use_gb_with_gb_free.dart';
import './../../../steps/the_downloads_tab_is_displayed.dart';
import './../../../steps/the_footer_shows.dart';
import './../../../steps/a_partial_entry_of_mb.dart';
import './../../../steps/the_user_deletes_the_partial_entry.dart';
import './../../../steps/the_inprogress_figure_drops_by_mb.dart';
import './../../../steps/the_downloads_tab_footer_is_shown.dart';
import './../../../steps/the_user_taps.dart';
import './../../../steps/the_library_storage_view_opens.dart';
import './../../../steps/a_screen_reader_is_on.dart';
import './../../../steps/a_screen_reader_reads_the_footer.dart';
import './../../../steps/it_reads_one_sentence_with_units_spelled_out.dart';

void main() {
  group('''Storage summary and deleting downloads''', () {
    testWidgets('''Summary figures''', (tester) async {
      await twoPartialDownloadsUseMbAndDownloadedBooksUseGbWithGbFree(
        tester,
        500,
        4,
        12,
      );
      await theDownloadsTabIsDisplayed(tester);
      await theFooterShows(
        tester,
        '500 MB in progress, 4 GB downloaded, 12 GB free',
      );
    }, tags: ['wip']);
    testWidgets('''Delete frees space''', (tester) async {
      await aPartialEntryOfMb(tester, 500);
      await theUserDeletesThePartialEntry(tester);
      await theInprogressFigureDropsByMb(tester, 500);
    }, tags: ['wip']);
    testWidgets('''Finished audio is managed in the library''', (tester) async {
      await theDownloadsTabFooterIsShown(tester);
      await theUserTaps(tester, 'Manage downloaded books');
      await theLibraryStorageViewOpens(tester);
    }, tags: ['wip']);
    testWidgets('''Summary is readable''', (tester) async {
      await aScreenReaderIsOn(tester);
      await theDownloadsTabFooterIsShown(tester);
      await aScreenReaderReadsTheFooter(tester);
      await itReadsOneSentenceWithUnitsSpelledOut(tester);
    }, tags: ['wip']);
  });
}
