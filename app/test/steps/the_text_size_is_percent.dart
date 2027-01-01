import 'package:flutter_test/flutter_test.dart';

import '../support/ai_server_harness.dart';
import '../support/device_fixtures.dart';
import '../support/settings_overview_harness.dart';

/// Usage: the text size is {200} percent
Future<void> theTextSizeIsPercent(WidgetTester tester, num param1) async {
  useDevice(tester, phone, textScale: param1 / 100);
  await openFullOverview(tester, watched: true, aiAddress: homeAddress);
}
