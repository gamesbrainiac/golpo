import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/shell_harness.dart';

/// Usage: the system text scale is {200}%
Future<void> theSystemTextScaleIs(WidgetTester tester, num percent) async {
  device.textScale = percent / 100;
  applyDevice(tester);
  // A running app picks the new scale up on its next frame.
  if (golpoAppPumped) await tester.pumpAndSettle();
}
