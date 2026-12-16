import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: wired headphones are plugged in
Future<void> wiredHeadphonesArePluggedIn(WidgetTester tester) async {
  testPlayer.localOutputs.outputsNow = [
    phoneOutput(current: false),
    wiredOutput(current: true),
  ];
  await tester.pumpAndSettle();
}
