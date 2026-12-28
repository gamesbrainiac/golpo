import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the listener reads that it did not work and can be tried again, the switch stays on, and the next try works
Future<void>
theListenerReadsThatItDidNotWorkAndCanBeTriedAgainTheSwitchStaysOnAndTheNextTryWorks(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final words = listeningProblemText(ListeningProblem.recognitionFailed);
  expect(tab.message(tester), words);
  expect(words, contains('Try again'));
  expect(tab.follow.container.read(listeningEnabledProvider), isTrue);
  final before = await tab.heard(tester, 1);
  await tab.tap(tester, findMyPlaceKey);
  expect(await tab.heard(tester, 1), hasLength(before.length + 1));
}
