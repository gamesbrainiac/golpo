import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/play_on_harness.dart';
import '../support/player_harness.dart';

/// Usage: text size is {200} percent
///
/// The system text size, with a device whose name cannot fit one line.
Future<void> textSizeIsPercent(WidgetTester tester, num param1) async {
  device.textScale = param1 / 100;
  applyDevice(tester);
  testPlayer.localOutputs.outputsNow = [
    phoneOutput(),
    bluetoothOutput('long', longOutputName),
  ];
}
