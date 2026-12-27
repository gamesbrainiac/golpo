import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_report_harness.dart';

/// Usage: the device cannot open an address
Future<void> theDeviceCannotOpenAnAddress(WidgetTester tester) async {
  reportRig.hasBrowser = false;
}
