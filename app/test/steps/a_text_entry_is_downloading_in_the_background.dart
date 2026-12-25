import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: a text entry is downloading in the background
///
/// "Text for Dracula" downloads while two other texts finish and fail, all
/// with the app in the background and the watcher running.
Future<void> aTextEntryIsDownloadingInTheBackground(WidgetTester tester) async {
  final world = outcomeWorld..background = true;
  await startOutcomeApp(tester, location: AppRoutes.downloads);
  final items = [
    for (final t in ['Text for Dracula', 'Text for Emma', 'Text for Ivanhoe'])
      world.item(t, kind: DownloadKind.text),
  ];
  await setOutcomeQueue(tester, items);
  await setOutcomeQueue(tester, [
    items[0],
    world.moved(items[1], DownloadEntryState.finished),
    world.moved(
      items[2],
      DownloadEntryState.needsAttention,
      reason: 'auth-required',
      fix: DownloadManager.signInFix,
    ),
  ]);
}
