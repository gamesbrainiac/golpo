import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: the speaker goes offline
Future<void> theSpeakerGoesOffline(WidgetTester tester) async {
  testPlayer.cast.removeDevice(kitchen.id);
  await tester.pumpAndSettle();
}
