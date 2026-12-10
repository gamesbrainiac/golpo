import 'package:flutter_test/flutter_test.dart';

import '../support/notification_tap_harness.dart';

/// Usage: the user taps its body
Future<void> theUserTapsItsBody(WidgetTester tester) =>
    tapNotificationBody(tester);
