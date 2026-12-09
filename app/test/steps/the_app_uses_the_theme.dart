import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';

/// Usage: the app uses the {'dark'} theme
Future<void> theAppUsesTheTheme(WidgetTester tester, String brightness) async {
  expectAppTheme(tester, brightness);
}
