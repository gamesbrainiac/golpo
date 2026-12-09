import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: the system text scale is {200}%
Future<void> theSystemTextScaleIs(WidgetTester tester, num percent) async {
  device.textScale = percent / 100;
  applyDevice(tester);
}
