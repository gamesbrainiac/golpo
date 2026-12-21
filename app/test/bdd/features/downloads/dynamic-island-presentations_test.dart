// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['downloads', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_system_stopped_updating_or_ended_the_activity.dart';
import './../../../steps/the_app_is_opened_again.dart';
import './../../../steps/the_downloads_tab_shows_true_progress.dart';
import './../../../steps/a_new_activity_starts_if_the_queue_is_active.dart';

void main() {
  group('''Dynamic Island presentations''', () {
    testWidgets('''Update budget exhausted or time limit reached''', (
      tester,
    ) async {
      await theSystemStoppedUpdatingOrEndedTheActivity(tester);
      await theAppIsOpenedAgain(tester);
      await theDownloadsTabShowsTrueProgress(tester);
      await aNewActivityStartsIfTheQueueIsActive(tester);
    }, tags: ['wip']);
  });
}
