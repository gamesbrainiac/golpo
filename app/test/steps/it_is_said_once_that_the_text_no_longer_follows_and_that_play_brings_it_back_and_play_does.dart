import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/listening_tab_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it is said once that the text no longer follows and that play brings it back, and play does
Future<void>
itIsSaidOnceThatTheTextNoLongerFollowsAndThatPlayBringsItBackAndPlayDoes(
  WidgetTester tester,
) async {
  final tab = listeningTab;
  final said = tab.follow.rig.said;
  expect(said, [followingEnded]);
  expect(followingEnded, contains('Pressing play brings it back'));
  tab.narrator = (_, _) => null;
  await tab.pause(tester);
  expect(tab.following, isFalse);
  await tab.play(tester);
  tab.expectBackAt(tester, 1, estimatedBlock);
  expect(said, [followingEnded, followingAgain]);
  releaseScreenReader();
}
