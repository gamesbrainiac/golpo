// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['plugin-management', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_plugin_has_downloads_in_progress.dart';
import './../../../steps/the_user_opens_the_remove_confirmation_of.dart';
import './../../../steps/the_confirmation_has_no_sentence_about_downloads.dart';
import './../../../steps/the_confirmation_says.dart';
import './../../../steps/the_user_confirms_the_removal_in_the_dialog.dart';
import './../../../steps/the_downloads_are_cancelled_and_the_result_says.dart';
import './../../../steps/the_user_cancels_the_dialog.dart';
import './../../../steps/no_download_is_cancelled_and_the_plugin_stays_installed.dart';

void main() {
  group('''Removing a plugin cancels its in-progress downloads''', () {
    testWidgets('''Removal with no downloads in progress keeps its wording''', (
      tester,
    ) async {
      await thePluginHasDownloadsInProgress(tester, 'Mock Store', 0);
      await theUserOpensTheRemoveConfirmationOf(tester, 'Mock Store');
      await theConfirmationHasNoSentenceAboutDownloads(tester);
    });
    testWidgets('''Removal states how many downloads will be cancelled''', (
      tester,
    ) async {
      await thePluginHasDownloadsInProgress(tester, 'Mock Store', 3);
      await theUserOpensTheRemoveConfirmationOf(tester, 'Mock Store');
      await theConfirmationSays(
        tester,
        '3 downloads from this plugin are in progress and will be cancelled.',
      );
    });
    testWidgets('''Confirming removal cancels the in-progress downloads''', (
      tester,
    ) async {
      await thePluginHasDownloadsInProgress(tester, 'Mock Store', 2);
      await theUserOpensTheRemoveConfirmationOf(tester, 'Mock Store');
      await theUserConfirmsTheRemovalInTheDialog(tester);
      await theDownloadsAreCancelledAndTheResultSays(
        tester,
        2,
        'Removed Mock Store. 2 downloads cancelled.',
      );
    });
    testWidgets('''Cancelling the remove dialog cancels nothing''', (
      tester,
    ) async {
      await thePluginHasDownloadsInProgress(tester, 'Mock Store', 2);
      await theUserOpensTheRemoveConfirmationOf(tester, 'Mock Store');
      await theUserCancelsTheDialog(tester);
      await noDownloadIsCancelledAndThePluginStaysInstalled(tester);
    });
  });
}
