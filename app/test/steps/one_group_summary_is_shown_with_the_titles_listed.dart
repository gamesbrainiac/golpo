import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';

import '../support/notification_harness.dart';

/// Usage: one group summary {'5 audiobooks are ready'} is shown with the titles listed
Future<void> oneGroupSummaryIsShownWithTheTitlesListed(
  WidgetTester tester,
  String param1,
) async {
  final summaries = [
    for (final n in testNotifier.active.values)
      if (n.groupSummary) n,
  ];
  expect(summaries, hasLength(1));
  final summary = summaries.single;
  expect(summary.id, finishedSummaryNotificationId);
  expect(summary.title, param1);
  final children = [
    for (final n in testNotifier.shown)
      if (!n.groupSummary && n.groupKey == finishedNotificationGroup) n,
  ];
  expect(summary.lines, [
    for (final c in children) c.title.replaceFirst(RegExp(r' is ready$'), ''),
  ]);
}
