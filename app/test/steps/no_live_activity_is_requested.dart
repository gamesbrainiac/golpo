import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: no Live Activity is requested
Future<void> noLiveActivityIsRequested(WidgetTester tester) async {
  final platform = liveActivityWorld.platform;
  expect(platform.count('start'), 0);
  expect(platform.count('update'), 0);
  expect(platform.showing, isFalse);
}
