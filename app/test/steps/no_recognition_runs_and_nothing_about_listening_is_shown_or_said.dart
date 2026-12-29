import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_bar.dart';

import '../support/listening_tab_harness.dart';

/// Usage: no recognition runs, and nothing about listening is shown or said
Future<void> noRecognitionRunsAndNothingAboutListeningIsShownOrSaid(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  tab.follow.rig.said.clear();
  await tab.pause(tester);
  await tab.play(tester);
  expect(tab.recogniser.requests, isEmpty);
  expect(tab.seen, isEmpty);
  expect(tab.follow.rig.said, isEmpty);
  expect(find.byKey(listeningBarKey), findsNothing);
}
