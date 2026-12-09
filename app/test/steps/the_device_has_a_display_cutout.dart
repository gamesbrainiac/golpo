import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: the device has a display cutout
///
/// The phone gets its notch, status bar and gesture bar insets in portrait and
/// its side cut-outs in landscape.
Future<void> theDeviceHasADisplayCutout(WidgetTester tester) async {
  device.cutout = true;
  applyDevice(tester);
}
