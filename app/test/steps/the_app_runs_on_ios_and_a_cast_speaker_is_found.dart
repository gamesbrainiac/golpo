import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the app runs on iOS and a Cast speaker is found
Future<void> theAppRunsOnIosAndACastSpeakerIsFound(WidgetTester tester) async {
  testPlayer.platform = OutputPlatform.ios;
  testPlayer.cast.addDevice(kitchen);
}
