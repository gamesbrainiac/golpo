import 'package:flutter_test/flutter_test.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the notifications are shown
Future<void> theNotificationsAreShown(WidgetTester tester) =>
    settleOutcome(tester);
