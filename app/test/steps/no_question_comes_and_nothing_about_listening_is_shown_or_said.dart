import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no question comes and nothing about listening is shown or said
Future<void> noQuestionComesAndNothingAboutListeningIsShownOrSaid(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  await tab.pause(tester);
  await tab.play(tester);
  expect(tab.seen, isEmpty);
  expect(tab.follow.rig.said, everyElement(startsWith('Chapter ')));
  expect(find.byKey(listeningBarKey), findsNothing);
  expect(tab.recogniser.requests, isEmpty);
  // Nobody was asked, so nothing was chosen.
  expect(await tab.choice(tester), ListeningChoice.unasked);
}
