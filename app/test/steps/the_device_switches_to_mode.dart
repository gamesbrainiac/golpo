import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the device switches to {'light'} mode
Future<void> theDeviceSwitchesToMode(WidgetTester tester, String mode) =>
    setDeviceBrightness(tester, mode);
