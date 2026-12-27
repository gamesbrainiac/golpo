import 'package:flutter_test/flutter_test.dart';

import '../support/update_ui_harness.dart';

/// Usage: the latest release is newer than the installed version
///
/// The app 1.4.0 starts with the releases repository answering that the
/// latest stable release is v1.5.0.
Future<void> theLatestReleaseIsNewerThanTheInstalledVersion(
  WidgetTester tester,
) async {
  await startUpdateApp(tester);
}
