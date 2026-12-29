import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_controller.dart';

import '../support/listening_tab_harness.dart';

/// Usage: nothing is said, the switch stays on, and the next try works
Future<void> nothingIsSaidTheSwitchStaysOnAndTheNextTryWorks(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  expect(tab.seen, isEmpty);
  expect(tab.follow.rig.said, isEmpty);
  expect(tab.follow.container.read(listeningEnabledProvider), isTrue);
  expect(await tab.heard(tester, 1), isEmpty);
  tab.follow.seekTo(listeningPositionMs + 60000);
  await tab.play(tester);
  expect(await tab.heard(tester, 1), hasLength(1));
}
