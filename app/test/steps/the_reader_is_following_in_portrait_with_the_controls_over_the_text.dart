import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';
import '../support/text_panel_checks.dart';

/// Usage: the reader is following in portrait with the controls over the text
///
/// The panel's height reaches the reader as the bottom padding of the window;
/// here the window has it, so that the scripted audio of the follow rig drives
/// the reader. That the player hands the height on is what the other scenarios
/// and text_panel_test.dart show.
Future<void> theReaderIsFollowingInPortraitWithTheControlsOverTheText(
  WidgetTester tester,
) async {
  tester.view.padding = const FakeViewPadding(bottom: coveredHeight);
  addTearDown(tester.view.resetPadding);
  final f = await openAutoScroll(tester);
  expect(f.markerFraction(tester), lessThan(1));
}
