import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';

import '../support/live_activity_harness.dart';

/// Usage: the user disabled Live Activities for Golpo
Future<void> theUserDisabledLiveActivitiesForGolpo(WidgetTester tester) async {
  final world = liveActivityWorld;
  world.platform.available = LiveActivityAvailability.disabled;
  world.start();
}
