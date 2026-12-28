import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener reads that listening was switched off on this device, and the switch cannot be turned on again
Future<void>
theListenerReadsThatListeningWasSwitchedOffOnThisDeviceAndTheSwitchCannotBeTurnedOnAgain(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final words = listeningProblemText(ListeningProblem.microphoneRisk);
  expect(tab.message(tester), words);
  expect(words, contains('switched listening off on this device'));
  final state = tab.follow.container.read(listeningSwitchProvider).requireValue;
  expect(state.on, isFalse);
  expect(state.canChange, isFalse);
  expect(state.problem, ListeningSwitchProblem.microphoneRisk);
}
