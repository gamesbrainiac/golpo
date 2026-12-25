import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: one notification covers all {3} entries
Future<void> oneNotificationCoversAllEntries(
  WidgetTester tester,
  num param1,
) async {
  final shown = outcomeWorld.activeOf(DownloadNotificationType.attention);
  expect(shown, hasLength(1));
  final n = shown.single;
  expect(n.title, '$param1 downloads from LibriVox need attention');
  expect(n.lines, [for (var i = 1; i <= param1; i++) 'Title $i']);
}
