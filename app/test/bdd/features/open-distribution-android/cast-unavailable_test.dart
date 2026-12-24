// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['open-distribution-android', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/cast_cannot_be_initialised.dart';
import './../../../steps/the_picker_lists_the_other_outputs_and_shows_no_cast_entries_or_error_dialog.dart';

void main() {
  group('''Cast degrades gracefully''', () {
    testWidgets('''Cast unavailable''', (tester) async {
      await castCannotBeInitialised(tester);
      await thePickerListsTheOtherOutputsAndShowsNoCastEntriesOrErrorDialog(
        tester,
        'Play on',
      );
    }, tags: ['wip']);
  });
}
