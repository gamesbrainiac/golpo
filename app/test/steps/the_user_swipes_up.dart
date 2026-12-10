import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_scrubber.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user swipes up
///
/// A swipe up on a focused adjustable element is the increase action.
Future<void> theUserSwipesUp(WidgetTester tester) async {
  performSemantics(tester, playerScrubberKey, SemanticsAction.increase);
  await settlePlayer(tester);
}
