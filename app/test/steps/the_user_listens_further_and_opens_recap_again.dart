import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

import '../support/recap_harness.dart';

/// Usage: the user listens further and opens Recap again
Future<void> theUserListensFurtherAndOpensRecapAgain(
  WidgetTester tester,
) async {
  await tapRecap(tester, playerTabCoverKey);
  await recapWorld.play(4.5);
  await openRecapTab(tester);
}
