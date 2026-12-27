import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/update_check_harness.dart';
import '../support/update_ui_harness.dart';

/// Usage: the releases repository has no stable release
///
/// The repository answers 404 to "latest release", for the start-up check and
/// for a manual one.
Future<void> theReleasesRepositoryHasNoStableRelease(
  WidgetTester tester,
) async {
  await startUpdateApp(
    tester,
    script: [status(404), status(404)],
    location: AppRoutes.settings,
  );
}
