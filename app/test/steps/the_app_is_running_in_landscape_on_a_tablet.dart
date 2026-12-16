import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import 'the_app_is_running.dart';

/// Usage: the app is running in landscape on a tablet
Future<void> theAppIsRunningInLandscapeOnATablet(WidgetTester tester) async {
  useDevice(tester, tablet, landscape: true, cutout: true);
  await theAppIsRunning(tester);
}
