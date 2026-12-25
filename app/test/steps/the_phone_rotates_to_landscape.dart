import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: the phone rotates to landscape
Future<void> thePhoneRotatesToLandscape(WidgetTester tester) =>
    rotateDevice(tester, landscape: true);
