// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['unified-search', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_search_history_holds_and.dart';
import './../../../steps/the_user_taps_in_settings_and_confirms.dart';
import './../../../steps/the_app_restarts.dart';
import './../../../steps/the_search_history_is_empty.dart';

void main() {
  group('''Search history in Settings''', () {
    testWidgets('''History is cleared from Settings''', (tester) async {
      await theSearchHistoryHoldsAnd(tester, 'dracula', 'emma', 'ulysses');
      await theUserTapsInSettingsAndConfirms(tester, 'Clear search history');
      await theAppRestarts(tester);
      await theSearchHistoryIsEmpty(tester);
    });
  });
}
