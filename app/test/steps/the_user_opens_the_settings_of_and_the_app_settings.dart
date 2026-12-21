import 'package:flutter_test/flutter_test.dart';

import '../support/no_skip_setting_harness.dart';

/// Usage: the user opens the settings of {'Mock Store'} and the app settings
///
/// Opens the plugin's detail screen (where its settings live), then the
/// app's Settings, and reads every text of both by scrolling to the end.
Future<void> theUserOpensTheSettingsOfAndTheAppSettings(
  WidgetTester tester,
  String param1,
) => openAllSettings(tester, param1);
