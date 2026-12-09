import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app uses the {'light'} theme without restart
Future<void> theAppUsesTheThemeWithoutRestart(
  WidgetTester tester,
  String brightness,
) async {
  // The same app instance, never re-pumped, is what shows the new theme.
  expectAppTheme(tester, brightness);
}
