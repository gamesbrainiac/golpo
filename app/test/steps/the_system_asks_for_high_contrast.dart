import 'package:flutter_test/flutter_test.dart';

import '../support/text_panel_checks.dart';

/// Usage: the system asks for high contrast
Future<void> theSystemAsksForHighContrast(WidgetTester tester) async =>
    askForHighContrast(tester);
