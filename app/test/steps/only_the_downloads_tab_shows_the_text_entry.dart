import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: only the Downloads tab shows the text entry
///
/// Its row is drawn; the queue summary the progress notification would show
/// leaves texts out.
Future<void> onlyTheDownloadsTabShowsTheTextEntry(WidgetTester tester) async {
  expect(find.textContaining('Text for Dracula'), findsWidgets);
  final summary = buildQueueSummary(
    outcomeWorld.downloads.controller.current,
    progressOn: true,
  );
  expect(summary?.title ?? '', isNot(contains('Text for')));
}
