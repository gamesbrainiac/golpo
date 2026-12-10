import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: the system text size is {200} percent
Future<void> theSystemTextSizeIsPercent(
  WidgetTester tester,
  num percent,
) async {
  device.textScale = percent / 100;
  applyDevice(tester);
}
