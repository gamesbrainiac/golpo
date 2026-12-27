import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the reason says that this audio file cannot be read, not that something did not work
Future<void>
theReasonSaysThatThisAudioFileCannotBeReadNotThatSomethingDidNotWork(
  WidgetTester tester,
) async {
  final seen = listeningTab.seen;
  final reason = listeningProblemText(ListeningProblem.audioUnreadable);
  expect(seen, contains(reason));
  expect(reason, startsWith('The audio file cannot be read here.'));
  expect(seen, isNot(contains(listeningProblemText(ListeningProblem.failed))));
  listeningTab.expectNothingMoved(tester);
}
