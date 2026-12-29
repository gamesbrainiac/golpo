import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_attempts_text.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the last attempts say that this audio file cannot be read, not that something did not work
Future<void>
theLastAttemptsSayThatThisAudioFileCannotBeReadNotThatSomethingDidNotWork(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final said = attemptLines(tab.attempts.first);
  expect(said.first, 'Reason: the audio file could not be read');
  expect(said.join(), isNot(contains('something else went wrong')));
  expect(tab.seen, isEmpty);
  tab.expectNothingMoved(tester);
}
