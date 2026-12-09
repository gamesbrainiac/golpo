import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: the device is rotated to {'landscape'}
Future<void> theDeviceIsRotatedTo(WidgetTester tester, String orientation) =>
    rotateDevice(tester, landscape: orientation == 'landscape');
