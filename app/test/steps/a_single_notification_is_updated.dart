import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: a single notification is updated
///
/// The one summary notification got every file's progress, in order.
Future<void> aSingleNotificationIsUpdated(WidgetTester tester) async {
  final platform = progressNotificationWorld.platform;
  final percents = [for (final s in platform.published) s.percent];
  expect(percents.length, greaterThanOrEqualTo(12));
  expect(percents.last, 100);
  for (var i = 1; i < percents.length; i++) {
    expect(percents[i]!, greaterThanOrEqualTo(percents[i - 1]!));
  }
  expect(platform.shown.title, 'Twelve Files');
  expect(platform.shown.text, endsWith('2 queued'));
}
