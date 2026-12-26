import 'package:flutter_test/flutter_test.dart';

import '../support/notification_privacy_harness.dart';

/// Usage: the device is locked
///
/// The notifications are built for the lock screen: [it_contains_titles...]
/// checks they may show there.
Future<void> theDeviceIsLocked(WidgetTester tester) async {
  privacyWorld.locked = true;
}
