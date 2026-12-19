import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/watched_folder_harness.dart';

/// Usage: the watcher is off
Future<void> theWatcherIsOff(WidgetTester tester) async {
  final watcher = await runningWatcher(tester);
  await tester.runAsync(watcher.whenIdle);
  expect(watcher.status, WatchedFolderStatus.unavailable);
}
