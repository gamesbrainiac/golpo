import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/destinations.dart';

import '../support/update_check_harness.dart';
import '../support/update_ui_harness.dart';

/// Usage: the installed version equals the latest
///
/// The app 1.5.0 starts on Settings; the repository's latest is v1.5.0, for
/// the start-up check and for a manual one.
Future<void> theInstalledVersionEqualsTheLatest(WidgetTester tester) async {
  await startUpdateApp(
    tester,
    installed: '1.5.0',
    script: [okJson(updateRelease('v1.5.0')), okJson(updateRelease('v1.5.0'))],
    location: AppRoutes.settings,
  );
}
