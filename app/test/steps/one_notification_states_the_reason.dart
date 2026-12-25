import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: one notification states the reason
///
/// Each entry has exactly one notification, and it says why in the
/// Downloads tab's own words.
Future<void> oneNotificationStatesTheReason(WidgetTester tester) async {
  final world = outcomeWorld;
  final shown = world.activeOf(DownloadNotificationType.attention);
  final items = world.downloads.controller.current;
  expect(shown, hasLength(items.length));
  for (final item in items) {
    final mine = [
      for (final n in shown)
        if (n.title == '${item.entry.title} needs attention') n,
    ];
    expect(mine, hasLength(1), reason: item.entry.title);
    expect(mine.single.body, DownloadsText.attention(item));
  }
}
