import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the device is in {'light'} mode
Future<void> theDeviceIsInMode(WidgetTester tester, String mode) =>
    setDeviceBrightness(tester, mode);
