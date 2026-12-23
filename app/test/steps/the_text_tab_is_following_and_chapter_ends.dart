import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the Text tab is following and chapter {3} ends
Future<void> theTextTabIsFollowingAndChapterEnds(
  WidgetTester tester,
  num param1,
) async {
  // Audio chapter 3 is index 2; text chapters match audio chapters one to one.
  await openFollow(tester, audio: param1.toInt() - 1);
}
