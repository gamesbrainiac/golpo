import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/watched_folder_harness.dart';

/// Usage: the chosen folder is kept after restart
Future<void> theChosenFolderIsKeptAfterRestart(WidgetTester tester) async {
  expect(await storedWatchedFolder(tester), watchedTree);
  // Restart: the app is torn down and started again on the same library.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  await pumpWatchedFolderSettings(tester, force: true);
  expect(find.text('Audiobooks'), findsOneWidget);
}
