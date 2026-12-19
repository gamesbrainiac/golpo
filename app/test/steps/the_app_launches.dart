import 'package:flutter_test/flutter_test.dart';

import '../support/watched_folder_harness.dart';

/// Usage: the app launches
///
/// The app starts on Settings, as on Android, over the scenario's library.
Future<void> theAppLaunches(WidgetTester tester) async {
  await pumpWatchedFolderSettings(tester);
}
