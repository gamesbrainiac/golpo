import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: a pause finds the place
Future<void> aPauseFindsThePlace(WidgetTester tester) async {
  final tab = listeningTabOrNull ?? await openListeningTab(tester);
  final audio = tab.follow.audioChapter!;
  expect(await tab.heard(tester, audio), isEmpty);
  tab.focusContents(tester);
  await tab.pause(tester);
  expect(await tab.heard(tester, audio), hasLength(1));
}
