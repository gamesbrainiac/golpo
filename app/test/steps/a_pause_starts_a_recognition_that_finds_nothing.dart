import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: a pause starts a recognition that finds nothing
Future<void> aPauseStartsARecognitionThatFindsNothing(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  tab.narrator = (_, _) => null;
  tab.follow.rig.said.clear();
  await tab.pause(tester);
  expect(tab.recogniser.requests, hasLength(1));
}
