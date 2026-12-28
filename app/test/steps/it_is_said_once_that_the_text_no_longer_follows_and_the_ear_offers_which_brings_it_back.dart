import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/listening/listening_ear.dart';
import 'package:golpo/features/player/text/listening/listening_text.dart';

import '../support/estimate_a11y_harness.dart' show performCustomAction;
import '../support/listening_tab_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it is said once that the text no longer follows, and the ear offers {'Go to the estimated position'}, which brings it back
Future<void>
itIsSaidOnceThatTheTextNoLongerFollowsAndTheEarOffersWhichBringsItBack(
  WidgetTester tester,
  String param1,
) async {
  final tab = listeningTab;
  final said = tab.follow.rig.said;
  expect(said, [followingEnded]);
  final ear = tester.getSemantics(find.byKey(findMyPlaceKey));
  expect(ear.hint, findMyPlaceHint);
  performCustomAction(ear, param1);
  await tab.settle(tester);
  tab.expectBackAt(tester, 1, estimatedBlock);
  expect(said, [followingEnded, followingAgain]);
  expect(tab.recogniser.requests, isEmpty, reason: 'nothing was asked');
  releaseScreenReader();
}
