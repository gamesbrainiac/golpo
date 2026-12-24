import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/notification_harness.dart';

/// Usage: {'Download progress'} has low importance
///
/// The channel is created below the default importance, so it makes no sound
/// or banner; Android lets the user change it in the system settings.
Future<void> hasLowImportance(WidgetTester tester, String param1) async {
  final channel = testNotifier.channels.singleWhere((c) => c.name == param1);
  expect(channel.importance, LocalNotificationImportance.low);
}
