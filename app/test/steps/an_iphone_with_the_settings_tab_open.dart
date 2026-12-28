import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/shell/app_router.dart';

import '../support/shell_harness.dart';

/// Usage: an iPhone with the Settings tab open
///
/// The last step of the scenario takes the platform back.
Future<void> anIphoneWithTheSettingsTabOpen(WidgetTester tester) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  await pumpGolpoApp(tester, location: AppRoutes.settings);
}
