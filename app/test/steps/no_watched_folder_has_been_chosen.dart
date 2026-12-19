import 'package:flutter_test/flutter_test.dart';

import '../support/watched_folder_harness.dart';

/// Usage: no watched folder has been chosen
Future<void> noWatchedFolderHasBeenChosen(WidgetTester tester) async {
  expect(await storedWatchedFolder(tester), isNull);
}
