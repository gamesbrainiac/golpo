// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['app-shell', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/an_iphone_with_a_dialog_open_whose_text_field_holds.dart';
import './../../../steps/the_user_taps_the_title_of_the_dialog.dart';
import './../../../steps/the_keyboard_is_closed.dart';
import './../../../steps/the_dialog_is_still_open_with_the_text.dart';

void main() {
  group('''Leaving a text field on iPhone and iPad''', () {
    testWidgets('''A field in a dialog''', (tester) async {
      await anIphoneWithADialogOpenWhoseTextFieldHolds(tester, 'Notes');
      await theUserTapsTheTitleOfTheDialog(tester);
      await theKeyboardIsClosed(tester);
      await theDialogIsStillOpenWithTheText(tester, 'Notes');
    });
  });
}
