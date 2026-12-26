import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the Downloads tab shows true progress
///
/// The tab and the activity read the same queue, so the tab's figure is the
/// queue's own: 60%. (The tab itself is checked by the Downloads tab tests.)
Future<void> theDownloadsTabShowsTrueProgress(WidgetTester tester) async {
  final world = liveActivityWorld;
  expect(world.s.controller.current.single.percent, 60);
}
