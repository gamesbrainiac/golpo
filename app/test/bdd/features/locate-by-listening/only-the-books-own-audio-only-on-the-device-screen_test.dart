// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@Tags(['locate-by-listening', 'widget'])
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import './../../../steps/the_system_could_recognise_the_language_only_through_a_server.dart';
import './../../../steps/the_listener_pauses_with_the_text_tab_showing.dart';
import './../../../steps/nothing_is_recognised_and_the_last_attempts_say_that_the_device_cannot_do_it.dart';

void main() {
  group('''Only the book's own audio, only on the device''', () {
    testWidgets('''No recognition on the device means none''', (tester) async {
      await theSystemCouldRecogniseTheLanguageOnlyThroughAServer(tester);
      await theListenerPausesWithTheTextTabShowing(tester);
      await nothingIsRecognisedAndTheLastAttemptsSayThatTheDeviceCannotDoIt(
        tester,
      );
    });
  });
}
