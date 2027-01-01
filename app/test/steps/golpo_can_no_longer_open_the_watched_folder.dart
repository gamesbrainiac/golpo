import 'package:flutter_test/flutter_test.dart';

import '../support/settings_overview_harness.dart';
import '../support/watched_folder_harness.dart';

/// Usage: Golpo can no longer open the watched folder
Future<void> golpoCanNoLongerOpenTheWatchedFolder(WidgetTester tester) async {
  seedWatchedTree();
  importRigDocuments().revoke(watchedTree);
  await openFullOverview(tester, watched: true);
}
