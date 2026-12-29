import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../support/listening_attempts_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: the attempt is listed with its time and cause, without any word that was heard and without the name of the book
Future<void>
theAttemptIsListedWithItsTimeAndCauseWithoutAnyWordThatWasHeardAndWithoutTheNameOfTheBook(
  WidgetTester tester,
) async {
  final shown = [
    for (final text in tester.widgetList<Text>(find.byType(Text))) text.data,
  ].join('\n');
  final attempt = appContainer(tester)
      .read(listeningAttemptLogProvider)
      .attempts
      .single;
  final minute = attempt.at.toLocal().minute.toString().padLeft(2, '0');
  expect(
    shown,
    matches('${attempt.at.toLocal().year}-.*:$minute:.*when the text opened'),
  );
  expect(shown, contains('Cause 1: SFSpeechErrorDomain 1 (SpeechTranscriber)'));
  for (final secret in attemptSecrets) {
    expect(shown, isNot(contains(secret)));
  }
}
