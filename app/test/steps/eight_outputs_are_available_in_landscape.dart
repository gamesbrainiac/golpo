import 'package:flutter_test/flutter_test.dart';

import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: eight outputs are available in landscape
Future<void> eightOutputsAreAvailableInLandscape(WidgetTester tester) async {
  holdPhoneInLandscape(tester);
  testPlayer.localOutputs.outputsNow = manyOutputs(8);
}
