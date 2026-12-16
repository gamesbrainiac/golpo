import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: a wired headset is plugged in
Future<void> aWiredHeadsetIsPluggedIn(WidgetTester tester) async {
  testPlayer.localOutputs.outputsNow = [
    ...testPlayer.localOutputs.outputsNow,
    wiredOutput(),
  ];
  await tester.pumpAndSettle();
}
