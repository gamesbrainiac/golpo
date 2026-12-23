import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: audio is in {'Opening credits'} with no match
///
/// The opening credits are the first audio chapter, which has no text.
Future<void> audioIsInWithNoMatch(WidgetTester tester, String param1) async {
  await openFollow(tester, matches: [null, 0, 1, 2, 3, 4], audio: 0);
}
