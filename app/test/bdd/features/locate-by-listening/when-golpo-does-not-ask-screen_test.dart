// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_listener_was_never_asked_on_a_device_that_cannot_listen_to_this_text.dart';
import './../../../steps/the_text_of_a_book_is_shown.dart';
import './../../../steps/no_question_comes_and_nothing_about_listening_is_shown_or_said.dart';
import './../../../steps/the_listener_was_never_asked_on_a_device_that_is_ready_to_listen.dart';
import './../../../steps/the_book_is_open_with_cover_showing_and_then_a_dialog_lies_over_the_text.dart';
import './../../../steps/the_question_comes_only_when_the_text_shows_and_the_dialog_is_closed.dart';
import './../../../steps/the_switch_is_on_and_the_system_has_no_permission_for_golpo.dart';
import './../../../steps/golpo_asks_once_and_the_system_is_asked_only_after_a_yes.dart';

void main() {
  group('''When Golpo does not ask''', () {
    testWidgets('''A device that cannot listen''', (tester) async {
      await theListenerWasNeverAskedOnADeviceThatCannotListenToThisText(tester);
      await theTextOfABookIsShown(tester);
      await noQuestionComesAndNothingAboutListeningIsShownOrSaid(tester);
    });
    testWidgets('''The question waits''', (tester) async {
      await theListenerWasNeverAskedOnADeviceThatIsReadyToListen(tester);
      await theBookIsOpenWithCoverShowingAndThenADialogLiesOverTheText(tester);
      await theQuestionComesOnlyWhenTheTextShowsAndTheDialogIsClosed(tester);
    });
    testWidgets('''A switch that is on without a permission''', (tester) async {
      await theSwitchIsOnAndTheSystemHasNoPermissionForGolpo(tester);
      await theTextOfABookIsShown(tester);
      await golpoAsksOnceAndTheSystemIsAskedOnlyAfterAYes(tester);
    });
  });
}
