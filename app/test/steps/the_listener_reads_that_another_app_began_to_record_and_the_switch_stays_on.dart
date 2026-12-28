import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener reads that another app began to record, and the switch stays on
Future<void> theListenerReadsThatAnotherAppBeganToRecordAndTheSwitchStaysOn(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final words = listeningProblemText(ListeningProblem.otherRecording);
  expect(tab.message(tester), words);
  expect(words, contains('Another app began to record'));
  expect(tab.follow.container.read(listeningEnabledProvider), isTrue);
  expect(tab.recogniser.supportNow, SpeechSupport.ready);
}
